#!/usr/bin/env bash
# qbt-password-fix.sh — set a known qBittorrent WebUI password, then wire it into Pilotarr.
# qbt stores PBKDF2-HMAC-SHA512 (100k iters, 16-byte salt, 64-byte dk) as @ByteArray(salt:dk).
set -euo pipefail
KC="sudo kubectl --kubeconfig=/etc/rancher/k3s/k3s.yaml"
NEWPASS="aPXv5Dxau2pk70xk"
CONF=/data/media/config/qbittorrent/qBittorrent/qBittorrent.conf

echo "=== 1. stop qbt (MUST be down so it cannot overwrite the conf on exit) ==="
$KC -n media scale deploy/qbittorrent --replicas=0
for i in $(seq 1 30); do $KC -n media get pods -l app=qbittorrent --no-headers 2>/dev/null | grep -q . || break; sleep 2; done
$KC -n media get pods -l app=qbittorrent 2>&1 || true

echo "=== 2. backup + new hash ==="
cp -a "$CONF" "$CONF.bak-$(date +%Y%m%d-%H%M%S)"

NEWHASH=$(python3 - "$NEWPASS" << 'PYEOF'
import sys, os, base64, hashlib
pw = sys.argv[1].encode()
salt = os.urandom(16)
dk = hashlib.pbkdf2_hmac("sha512", pw, salt, 100000, dklen=64)
print("@ByteArray(" + base64.b64encode(salt).decode() + ":" + base64.b64encode(dk).decode() + ")")
PYEOF
)

python3 - "$CONF" "$NEWHASH" << 'PYEOF'
import sys
p, h = sys.argv[1], sys.argv[2]
lines = open(p).read().splitlines(True)
for i, l in enumerate(lines):
    if l.startswith("WebUI\\Password_PBKDF2="):
        lines[i] = 'WebUI\\Password_PBKDF2="' + h + '"\n'
open(p, "w").write("".join(lines))
print("qbt conf updated")
PYEOF

echo "=== 3. start qbt back up ==="
$KC -n media scale deploy/qbittorrent --replicas=1
$KC -n media rollout status deploy/qbittorrent --timeout=120s
sleep 5

echo "=== 3. login test (admin) ==="
curl -s --max-time 8 "http://127.0.0.1:8082/api/v2/auth/login" -d "username=admin&password=$NEWPASS" | head -c 40; echo

echo "=== 4. update Pilotarr service ==="
CJ=/tmp/pl-cookies
curl -s -c $CJ -X POST http://10.43.106.252:8000/api/auth/login -H "Content-Type: application/json" \
  -d "{\"username\":\"pilotarr\",\"password\":\"$NEWPASS\"}" -o /dev/null
curl -s -b $CJ -X PUT "http://10.43.106.252:8000/api/services/qbittorrent" -H "Content-Type: application/json" \
  -d "{\"username\":\"admin\",\"password\":\"$NEWPASS\"}" | head -c 300; echo
curl -s -b $CJ -X POST "http://10.43.106.252:8000/api/services/qbittorrent/test" | head -c 300; echo
echo "--- status ---"
curl -s -b $CJ "http://10.43.106.252:8000/api/services/qbittorrent" | python3 -c "import json,sys; d=json.load(sys.stdin); print('test_status:', d.get('test_status'), '|', d.get('test_message'))"
