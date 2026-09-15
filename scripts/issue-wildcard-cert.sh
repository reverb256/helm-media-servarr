#!/usr/bin/env bash
# issue-wildcard-cert.sh — issue *.lan wildcard signed by the Homelab Root CA (on nexus)
# Replaces the self-signed wildcard. Root CA: /etc/ssl/homelab-ca.{crt,key} (CN=Homelab Root CA, O=Reverb256)
# SANs cover all media vhosts + host IPs (LAN 10.1.1.120/100, tailnet 100.76.105.73).
set -euo pipefail
cd /etc/ssl
STAMP=$(date +%Y%m%d-%H%M%S)
[ -f wildcard.lan.crt ] && cp -a wildcard.lan.crt "wildcard.lan.crt.bak-$STAMP"
[ -f wildcard.lan.key ] && cp -a wildcard.lan.key "wildcard.lan.key.bak-$STAMP"

SAN='DNS:*.lan,DNS:*.media.lan,DNS:media.lan,DNS:jellyfin.lan,DNS:sonarr.lan,DNS:radarr.lan,DNS:prowlarr.lan,DNS:bazarr.lan,DNS:qb.lan,DNS:jackett.lan,DNS:pilotarr.lan,DNS:lidarr.lan,DNS:readarr.lan,DNS:jellyseerr.lan,DNS:tubearchivist.lan,DNS:nexus.lan,DNS:localhost,IP:127.0.0.1,IP:10.1.1.120,IP:10.1.1.100,IP:100.76.105.73'

openssl req -new -newkey rsa:2048 -nodes -keyout wildcard.lan.key -out /tmp/wildcard.lan.csr \
  -subj "/CN=*.lan/O=Reverb256/C=CA"

cat > /tmp/wildcard.lan.ext << EOF
subjectAltName=$SAN
basicConstraints=CA:FALSE
keyUsage=digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
EOF

openssl x509 -req -in /tmp/wildcard.lan.csr -CA homelab-ca.crt -CAkey homelab-ca.key \
  -CAcreateserial -out wildcard.lan.crt -days 825 -sha256 -extfile /tmp/wildcard.lan.ext

cat wildcard.lan.crt homelab-ca.crt > wildcard.lan.fullchain.crt
chmod 600 wildcard.lan.key
chmod 644 wildcard.lan.crt wildcard.lan.fullchain.crt
rm -f /tmp/wildcard.lan.csr /tmp/wildcard.lan.ext

echo "=== NEW CERT ==="
openssl x509 -in wildcard.lan.crt -noout -subject -issuer -dates -ext subjectAltName
echo "=== CHAIN VERIFY ==="
openssl verify -CAfile homelab-ca.crt wildcard.lan.crt
