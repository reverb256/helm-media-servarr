#!/usr/bin/env bash
# zephyr-unified-dns.sh — retire local unbound, point resolver at nexus (canonical)
# 2026-09-15: unified DNS refactor. Nexus unbound (10.1.1.120 / 100.76.105.73) is THE resolver.
set -euo pipefail

echo "=== retiring zephyr unbound (duplicate, dead since 09-12) ==="
systemctl disable --now unbound 2>/dev/null || true
systemctl mask unbound 2>/dev/null || true

echo "=== pointing NetworkManager at nexus ==="
CON="Wired connection 1"
nmcli con mod "$CON" ipv4.dns "10.1.1.120 100.76.105.73 1.1.1.1" ipv4.ignore-auto-dns yes
nmcli con up "$CON" >/dev/null 2>&1 || nmcli device reapply enp38s0
sleep 4

echo "=== resolved status ==="
resolvectl status enp38s0 2>/dev/null | grep -E "DNS Servers|DNS Domain|Current DNS" | head -6

echo "=== resolution tests ==="
for n in media.lan sonarr.media.lan nexus.lan zephyr.lan lidarr.media.lan; do
  printf "%-24s " "$n"
  getent hosts "$n" | head -1 || echo "FAIL"
done

echo "=== direct drill (canonical) ==="
drill media.lan @10.1.1.120 2>&1 | grep -A2 "ANSWER SECTION" | head -4
drill jellyfin.media.lan @100.76.105.73 2>&1 | grep -A2 "ANSWER SECTION" | head -4
