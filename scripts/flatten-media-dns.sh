#!/usr/bin/env bash
# flatten-media-dns.sh — add flat *.lan media records to the nexus unbound zone.
# Canonical names: sonarr.lan … readarr.lan; legacy *.media.lan stay as aliases.
set -euo pipefail
ZONE=/etc/unbound/local-dns.conf
RECORDS="sonarr radarr prowlarr bazarr jackett qb jellyfin tubearchivist pilotarr jellyseerr lidarr readarr"
NEED=""
for r in $RECORDS; do
  if ! grep -q "\"$r.lan. IN A 10.1.1.120\"" "$ZONE"; then NEED="$NEED $r"; fi
done
if [ -n "$NEED" ]; then
  {
    echo ""
    echo "# 2026-09-15: flat *.lan media names (canonical; *.media.lan retained as aliases)"
    for r in $NEED; do echo "local-data: \"$r.lan. IN A 10.1.1.120\""; done
  } >> "$ZONE"
  echo "added records:$NEED"
else
  echo "records already present"
fi
systemctl restart unbound
sleep 1
echo "unbound: $(systemctl is-active unbound)"
for r in sonarr.lan jellyfin.lan qb.lan; do
  printf "%-14s -> " "$r"
  drill "$r" @127.0.0.1 2>/dev/null | grep -A1 "ANSWER SECTION" | tail -1 | awk "{print \$NF}"
done
