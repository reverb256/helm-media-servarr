#!/usr/bin/env bash
# File non-arr content into the vault (nexus).
# Usage: file-to-vault.sh <path> <Documentaries|Web|Extras> ["Optional New Name"]
set -euo pipefail
V=/data/media/vault
src="${1:?usage: file-to-vault.sh <path> <Documentaries|Web|Extras> [new-name]}"
cat="${2:?category required: Documentaries|Web|Extras}"
name="${3:-$(basename "$src")}"
case "$cat" in
  Documentaries|Web|Extras) ;;
  *) echo "bad category: $cat (use Documentaries|Web|Extras)"; exit 1 ;;
esac
if [ ! -e "$src" ]; then echo "no such path: $src"; exit 1; fi
if [ -e "$V/$cat/$name" ]; then echo "target exists: $V/$cat/$name"; exit 1; fi
sudo mv "$src" "$V/$cat/$name"
sudo chown -R 1000:1000 "$V/$cat/$name"
sudo chmod -R u+rwX,go+rX "$V/$cat/$name"
echo "filed: $V/$cat/$name"
echo "Jellyfin scans nightly; to scan now, use the jellyfin-mcp 'scan' action or the Jellyfin UI."
