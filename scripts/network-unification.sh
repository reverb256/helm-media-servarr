#!/usr/bin/env bash
# network-unification.sh — nexus network-layer changes for unified DNS + LAN access
# 2026-09-15: canonical resolver = nexus unbound. Adds tailnet listen + missing records + UFW LAN web rules.
set -euo pipefail
cd /etc/unbound
STAMP=$(date +%Y%m%d-%H%M%S)
cp -a unbound.conf "unbound.conf.bak-$STAMP"
cp -a local-dns.conf "local-dns.conf.bak-$STAMP"

# 1. Listen on tailnet IP too (cluster clients resolve the lan. zone over tailnet)
if ! grep -q "interface: 100.76.105.73" unbound.conf; then
  sed -i '/interface: 10.1.1.100/a\    interface: 100.76.105.73' unbound.conf
fi

# 2. Complete media records (lidarr + readarr)
if ! grep -q "lidarr.media.lan" local-dns.conf; then
  cat >> local-dns.conf << 'RECORDS'

# 2026-09-15: lidarr + readarr complete the stack
local-data: "lidarr.media.lan. IN A 10.1.1.120"
local-data: "readarr.media.lan. IN A 10.1.1.120"
RECORDS
fi

# 3. Validate + restart
unbound-checkconf
systemctl restart unbound
sleep 2

echo "=== UNBOUND VERIFY (local) ==="
drill media.lan @127.0.0.1 | grep -A2 "ANSWER SECTION" | head -4
drill lidarr.media.lan @127.0.0.1 | grep -A2 "ANSWER SECTION" | head -4
drill readarr.media.lan @127.0.0.1 | grep -A2 "ANSWER SECTION" | head -4

# 4. UFW — LAN access to web ports (nginx-rp vhosts land here)
ufw allow from 10.1.1.0/24 to any port 80 proto tcp comment 'LAN web nginx-rp'
ufw allow from 10.1.1.0/24 to any port 443 proto tcp comment 'LAN web nginx-rp'
echo "=== UFW STATUS ==="
ufw status | grep -E "80/tcp|443/tcp|53" | head -8
