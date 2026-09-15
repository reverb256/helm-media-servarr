#!/usr/bin/env bash
# pilotarr-auth-fix.sh — reset the pilotarr user's password so the portal API works.
# The users table has one user ("pilotarr") whose password is unknown; reset it to the
# value already designated in the pilotarr-secret (DEFAULT_ADMIN_PASSWORD).
set -euo pipefail
KC="sudo kubectl --kubeconfig=/etc/rancher/k3s/k3s.yaml"
NEWPASS="aPXv5Dxau2pk70xk"

echo "=== 1. generate bcrypt hash inside the backend image ==="
HASH=$($KC -n media exec deploy/pilotarr-backend -- python3 -c "import bcrypt,sys; print(bcrypt.hashpw(sys.argv[1].encode(), bcrypt.gensalt(rounds=12)).decode())" "$NEWPASS" 2>/dev/null | tr -d '\r')
if [ -z "$HASH" ]; then
  echo "bcrypt unavailable in backend image; trying passlib"
  HASH=$($KC -n media exec deploy/pilotarr-backend -- python3 -c "from passlib.hash import bcrypt; print(bcrypt.using(rounds=12).hash('$NEWPASS'))" 2>/dev/null | tr -d '\r')
fi
echo "hash: ${HASH:0:20}..."

echo "=== 2. update the users table ==="
$KC -n media exec deploy/pilotarr-mysql -- mysql -uroot -proot_pass_2024 pilotarr_db \
  -e "UPDATE users SET hashed_password='${HASH}', updated_at=NOW() WHERE username='pilotarr'; SELECT username, LEFT(hashed_password,10) AS hash_prefix FROM users;"

echo "=== 3. login test ==="
$KC -n media exec deploy/pilotarr-backend -- python3 -c "
import urllib.request, json
req = urllib.request.Request('http://localhost:8000/api/auth/login',
    data=json.dumps({'username':'pilotarr','password':'$NEWPASS'}).encode(),
    headers={'Content-Type':'application/json'}, method='POST')
try:
    with urllib.request.urlopen(req, timeout=10) as r:
        body = r.read().decode()
        print('LOGIN:', r.status, body[:200])
except urllib.error.HTTPError as e:
    print('LOGIN FAILED:', e.code, e.read().decode()[:200])
"
