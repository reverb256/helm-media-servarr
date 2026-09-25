#!/usr/bin/env bash
# set-qbt-webui-password.sh — rotate the qBittorrent WebUI password fleet-wide.
#
# BSM (Bitwarden Secrets Manager) is the source of truth. This script:
#   1. sets qbt-credentials.QBT_PASS in BSM (bws)
#   2. writes the matching PBKDF2 verifier into the LIVE qbt config on nexus
#   3. restarts the qbt service inside the pod and verifies a real login
#   4. updates cleanuparr's download-client row on forge
#   5. updates the in-cluster qBittorrent client in sonarr + radarr
#   6. force-syncs ESO so the k8s secret + all env consumers pick it up
#
# Run from zephyr. Usage:
#   ./set-qbt-webui-password.sh              # generate a 24-char random password
#   ./set-qbt-webui-password.sh 'mySecret'   # use a specific password
#
# Context (why the config path matters): qbt runs with XDG_CONFIG_HOME=/config,
# so it reads /config/qBittorrent/qBittorrent.conf. A config placed at the
# top-level /config/qBittorrent.conf is NEVER read (2026-09-25 incident: all
# API logins failed because the password verifier sat in the wrong file).
set -euo pipefail

QBT_SECRET_ID="1e13a839-6b4f-4c2c-88c5-b4d000435a64"   # BSM qbt-credentials.QBT_PASS
QBT_USER="j_kro"
QBT_URL="http://192.168.98.57:8082"                     # hostNetwork pod IP on nexus
QBT_CONF_DIR="/data/media/config/qbittorrent"
CLEANUPARR_DB="/home/j_kro/media-config/cleanuparr/cleanuparr.db"

NEW="${1:-}"
if [[ -z "$NEW" ]]; then
  NEW="$(LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom | head -c 24 || true)"
fi
[[ ${#NEW} -ge 12 ]] || { echo "password too short (min 12 chars)" >&2; exit 1; }

say() { printf '\n== %s\n' "$*"; }
sha12() { printf '%s' "$1" | sha256sum | cut -c1-12; }

# Resolve the live pod name (rollouts change the suffix).
QBT_POD="$(ssh -o ConnectTimeout=10 nexus "sudo -n k3s kubectl get pods -n media --no-headers | awk '/^qbittorrent-/{print \$1; exit}'")"
[[ -n "$QBT_POD" ]] || { echo "qbittorrent pod not found" >&2; exit 1; }

say "1/6 BSM: set qbt-credentials.QBT_PASS"
bws-run bws secret edit "$QBT_SECRET_ID" --value "$NEW" >/dev/null
BSM_SHA="$(bws-run bws secret get "$QBT_SECRET_ID" --output json | python3 -c 'import hashlib,json,sys; print(hashlib.sha256(json.load(sys.stdin)["value"].encode()).hexdigest()[:12])')"
[[ "$BSM_SHA" == "$(sha12 "$NEW")" ]] || { echo "BSM write verification failed" >&2; exit 1; }
echo "bsm value sha: $BSM_SHA (verified)"

say "2/6 qbt: write PBKDF2 verifier + restart"
python3 - "$NEW" <<'PY' > /tmp/qbt_pbkdf2_line
import base64, hashlib, os, sys
pw = sys.argv[1].encode()
salt = os.urandom(16)
dk = hashlib.pbkdf2_hmac("sha512", pw, salt, 100000, dklen=64)
print('WebUI\\Password_PBKDF2="@ByteArray(%s:%s)"' % (
    base64.b64encode(salt).decode(), base64.b64encode(dk).decode()))
PY
cat /tmp/qbt_pbkdf2_line | ssh -o ConnectTimeout=10 nexus 'cat > /tmp/qbt_line'
ssh -o ConnectTimeout=10 nexus "QBT_POD='$QBT_POD' QBT_CONF_DIR='$QBT_CONF_DIR' bash -s" <<'REMOTE'
set -euo pipefail
stop() { sudo -n k3s kubectl exec -n media "$QBT_POD" -c qbittorrent -- s6-svc "$1" /run/service/svc-qbittorrent; }
F="$QBT_CONF_DIR/qBittorrent/qBittorrent.conf"
stop -d || true
sleep 5
grep -av '^WebUI\\Password_PBKDF2=' "$F" > "$F.new"
cat /tmp/qbt_line >> "$F.new"
mv "$F.new" "$F"
chmod 0644 "$F"
stop -u
sleep 6
echo "qbt restarted with new verifier ($(grep -c 'Password_PBKDF2' "$F") line)"
REMOTE

say "3/6 verify login (polling — qbt needs a moment after restart)"
CODE=""
for _ in $(seq 1 18); do
  CODE="$(printf '%s' "$NEW" | ssh -o ConnectTimeout=10 nexus "curl -s -o /dev/null -w '%{http_code}' --max-time 10 -d 'username=$QBT_USER' --data-urlencode 'password@/dev/stdin' $QBT_URL/api/v2/auth/login")"
  [[ "$CODE" == 2* ]] && break
  sleep 5
done
[[ "$CODE" == 2* ]] || { echo "LOGIN FAILED (http $CODE) — stopping before consumers are touched" >&2; exit 1; }
echo "login ok (http $CODE)"

say "4/6 cleanuparr: update download-client row"
ssh -o ConnectTimeout=10 nexus 'sudo -n k3s kubectl -n media scale deploy/cleanuparr --replicas=0' >/dev/null
sleep 5
printf '%s' "$NEW" | ssh -o ConnectTimeout=10 forge "cat > /tmp/qbt_newpass && python3 - <<'PY'
import sqlite3
pw = open('/tmp/qbt_newpass').read().strip()
c = sqlite3.connect('$CLEANUPARR_DB')
cur = c.execute(\"UPDATE download_clients SET password=? WHERE name='qbittorrent'\", (pw,))
c.commit()
print('rows updated:', cur.rowcount)
PY
rm -f /tmp/qbt_newpass"
ssh -o ConnectTimeout=10 nexus 'sudo -n k3s kubectl -n media scale deploy/cleanuparr --replicas=1' >/dev/null
echo "cleanuparr restarted"

say "5/6 sonarr/radarr: in-cluster qBittorrent client"
cat > /tmp/upd_clients.py <<'PY'
#!/usr/bin/env python3
"""Update the in-cluster qBittorrent download-client password in Sonarr/Radarr.

Usage: upd_clients.py <app> <pod-ip> <port>
Reads the new password from /tmp/qbt_newpass and the app API key from
/data/media/config/<app>/config.xml. Only touches clients whose
implementation is QBittorrent AND host == "qbittorrent" (the in-cluster
instance) — krash2-qbt/krash3-qbt (Windows hosts) are left alone.
"""
import json
import sys
import urllib.request
import xml.etree.ElementTree as ET

app, ip, port = sys.argv[1], sys.argv[2], sys.argv[3]
pw = open("/tmp/qbt_newpass").read().strip()
key = ET.parse(f"/data/media/config/{app}/config.xml").getroot().findtext("ApiKey").strip()
base = f"http://{ip}:{port}/api/v3"


def call(method, path, body=None):
    req = urllib.request.Request(
        base + path,
        data=(json.dumps(body).encode() if body is not None else None),
        method=method,
        headers={"X-Api-Key": key, "Content-Type": "application/json"},
    )
    with urllib.request.urlopen(req, timeout=40) as r:
        t = r.read().decode()
        try:
            return r.status, json.loads(t)
        except Exception:
            return r.status, t


st, clients = call("GET", "/downloadclient")
if not isinstance(clients, list):
    print(app, "ERR GET /downloadclient:", st, str(clients)[:120])
    sys.exit(1)

updated = 0
for c in clients:
    if str(c.get("implementation", "")).lower() != "qbittorrent":
        continue
    fields = {f["name"]: f for f in c.get("fields", [])}
    host = str(fields.get("host", {}).get("value", "")).lower()
    if host != "qbittorrent":
        print(f"{app}: skip '{c['name']}' id={c['id']} (host={host})")
        continue
    if "password" not in fields:
        print(f"{app}: WARN '{c['name']}' has no password field; fields={list(fields)}")
        continue
    fields["password"]["value"] = pw
    body = dict(c)

    try:
        st, res = call("POST", "/downloadclient/test", body)
        test = f"test {st}"
    except urllib.error.HTTPError as e:
        test = f"test http {e.code}"
    except Exception as e:
        test = f"test err {type(e).__name__}"
    try:
        st2, res2 = call("PUT", f"/downloadclient/{c['id']}", body)
    except urllib.error.HTTPError as e:
        st2 = e.code
    print(f"{app}: '{c['name']}' id={c['id']} -> {test}, PUT {st2}")
    updated += 1

print(f"{app}: {updated} in-cluster client(s) updated")
PY
cat /tmp/upd_clients.py | ssh -o ConnectTimeout=10 nexus 'cat > /tmp/upd.py'
printf '%s' "$NEW" | ssh -o ConnectTimeout=10 nexus 'cat > /tmp/qbt_newpass'
ssh -o ConnectTimeout=10 nexus 'bash -s' <<'REMOTE'
set -euo pipefail
W="$(sudo -n k3s kubectl get pods -n media -o wide --no-headers)"
SIP="$(echo "$W" | awk '/^sonarr-/{print $6; exit}')"
RIP="$(echo "$W" | awk '/^radarr-/{print $6; exit}')"
python3 /tmp/upd.py sonarr "$SIP" 8989 | tail -6
python3 /tmp/upd.py radarr "$RIP" 7878 | tail -6
rm -f /tmp/upd.py /tmp/qbt_newpass
REMOTE

say "6/6 ESO force-sync (k8s secret + env consumers)"
ssh -o ConnectTimeout=10 nexus "sudo -n k3s kubectl -n media annotate externalsecret qbt-credentials force-sync=\$(date +%s) --overwrite" >/dev/null
sleep 20
K8S_SHA="$(ssh -o ConnectTimeout=10 nexus 'sudo -n k3s kubectl get secret qbt-credentials -n media -o jsonpath="{.data.QBT_PASS}" | base64 -d | sha256sum | cut -c1-12')"
[[ "$K8S_SHA" == "$BSM_SHA" ]] || { echo "WARN: k8s secret sha $K8S_SHA != bsm $BSM_SHA (ESO may still be reconciling)" >&2; exit 1; }

rm -f /tmp/qbt_pbkdf2_line /tmp/upd_clients.py
say "done"
echo "Rotation complete. Remaining manual step: rollout-restart env consumers if they cache credentials at boot:"
echo "  ssh nexus 'sudo -n k3s kubectl -n media rollout restart deploy/qbittorrent-mcp deploy/arrstack-mcp deploy/gamarr'"
