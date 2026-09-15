#!/usr/bin/env bash
# krash-import.sh — manage the krash2 -> *arr import pipeline (see README.md)
set -uo pipefail
R=/data/agents/krash-import
source "$R/keys.env" 2>/dev/null || true
K="sudo kubectl --kubeconfig=/etc/rancher/k3s/k3s.yaml"
cmd="${1:-status}"
case "$cmd" in
  manifest) bash "$R/pull-manifest.sh" ;;
  classify) python3 "$R/classify.py" ;;
  sync) bash "$R/rsync-krash2.sh" start ;;
  status)
    bash "$R/rsync-krash2.sh" status
    ls -l "$R"/reports/ 2>/dev/null | tail -5
    ;;
  import)
    app="${2:?app sonarr|radarr}"; folder="${3:?container folder}"
    shift 3
    key="$KEY_SONARR"; [ "$app" = "radarr" ] && key="$KEY_RADARR"
    OUT=$(timeout 400 $K exec -i -n media deploy/bazarr -- python3 - "$app" "$folder" "$key" "$@" < "$R/import-item.py" 2>&1)
    echo "$OUT"
    echo "$OUT" | grep '{"ok"' | tail -1 > "$R/state/last-import-$app.json"
    ;;
  *) echo "usage: krash-import.sh manifest|classify|sync|status|import <app> <folder> [--run]"; exit 2;;
esac
