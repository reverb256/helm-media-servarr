#!/usr/bin/env bash
# Pull a recursive file manifest of krash2 D:\Downloads over SSH (cluster key).
set -uo pipefail
R=/data/agents/krash-import
OUT=$R/krash2-manifest.csv
TS=$(date +%Y%m%d-%H%M%S)
ssh -i /home/j_kro/.ssh/id_ed25519_cluster -o BatchMode=yes -o ConnectTimeout=10 \
  -o ServerAliveInterval=15 krash@10.1.1.79 \
  'powershell -NoProfile -Command "Get-ChildItem -LiteralPath D:/Downloads -Recurse -File -Force -ErrorAction SilentlyContinue | Select-Object FullName,Length | ConvertTo-Csv -NoTypeInformation"' \
  > "$OUT.tmp-$TS" 2> "$R/reports/manifest.log"
if [ ! -s "$OUT.tmp-$TS" ]; then echo "PULL_FAIL empty"; exit 1; fi
mv "$OUT.tmp-$TS" "$OUT"
wc -l "$OUT"
echo "PULL_OK"
