#!/usr/bin/env bash
# install-homelab-ca-client.sh — install the Homelab Root CA into an Arch/CachyOS client trust store.
# Usage: sudo bash install-homelab-ca-client.sh [path-to-homelab-ca.crt]   (default /tmp/homelab-ca.crt)
set -euo pipefail
CA="${1:-/tmp/homelab-ca.crt}"
[ -f "$CA" ] || { echo "CA file not found: $CA"; exit 1; }
install -D -m 644 "$CA" /etc/ca-certificates/trust-source/anchors/homelab-ca.crt
# extraction tool differs by install: p11-kit provides `trust`, ca-certificates provides `update-ca-trust`
if command -v trust >/dev/null 2>&1; then
  trust extract-compat
elif command -v update-ca-trust >/dev/null 2>&1; then
  update-ca-trust extract
else
  echo "ERROR: neither 'trust' (p11-kit) nor 'update-ca-trust' found"; exit 1
fi
echo "=== installed ==="
update-ca-trust 2>/dev/null | head -1 || true
ls -la /etc/ca-certificates/trust-source/anchors/homelab-ca.crt
# prove it: the extracted bundle must contain the CA
grep -q "Homelab Root CA" /etc/ssl/certs/ca-certificates.crt && echo "bundle contains Homelab Root CA" || echo "WARN: bundle missing CA"
