#!/usr/bin/env bash
# qbt-unban.sh — clear qbt's webui IP ban (in-memory; cleared by restart) and set a lenient threshold.
# 2026-09-15: the ban accumulated from pre-patch pilotarr auth failures (doubled port + 204 misread).
set -euo pipefail
KC="sudo kubectl --kubeconfig=/etc/rancher/k3s/k3s.yaml"
CONF=/data/media/config/qbittorrent/qBittorrent/qBittorrent.conf

echo "=== 0. ban keys in conf ==="
grep -iE "ban" "$CONF" || echo "(no ban keys)"

echo "=== 1. stop qbt (edit conf with qbt down) ==="
$KC -n media scale deploy/qbittorrent --replicas=0
for i in $(seq 1 30); do $KC -n media get pods -l app=qbittorrent --no-headers 2>/dev/null | grep -q . || break; sleep 2; done

echo "=== 2. set IPBanThreshold=100 (lenient) ==="
cp -a "$CONF" "$CONF.bak-$(date +%Y%m%d-%H%M%S)"
python3 - "$CONF" << 'PYEOF'
import sys
p = sys.argv[1]
lines = open(p).read().splitlines(True)
for i, l in enumerate(lines):
    if l.startswith("WebUI\\IPBanThreshold="):
        lines[i] = "WebUI\\IPBanThreshold=100\n"
        break
else:
    for i, l in enumerate(lines):
        if l.strip() == "[Preferences]":
            lines.insert(i + 1, "WebUI\\IPBanThreshold=100\n")
            break
open(p, "w").write("".join(lines))
print("threshold updated")
PYEOF
grep "IPBanThreshold" "$CONF"

echo "=== 3. start qbt back ==="
$KC -n media scale deploy/qbittorrent --replicas=1
$KC -n media rollout status deploy/qbittorrent --timeout=120s
sleep 12

echo "=== 4. qbt login sanity ==="
curl -s -o /dev/null -w "qbt login: HTTP %{http_code}\n" --max-time 8 "http://127.0.0.1:8082/api/v2/auth/login" -d "username=admin&password=aPXv5Dxau2pk70xk"

echo "=== 5. pilotarr retest ==="
CJ=/tmp/pl-cookies
curl -s -c $CJ -X POST http://10.43.106.252:8000/api/auth/login -H "Content-Type: application/json" \
  -d '{"username":"pilotarr","password":"aPXv5Dxau2pk70xk"}' -o /dev/null
curl -s -b $CJ -X POST "http://10.43.106.252:8000/api/services/qbittorrent/test" | head -c 200; echo
curl -s -b $CJ "http://10.43.106.252:8000/api/services/qbittorrent" | python3 -c "import json,sys; d=json.load(sys.stdin); print('RESULT:', d.get('test_status'), '|', d.get('test_message'))"
