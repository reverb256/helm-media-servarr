#!/usr/bin/env bash
R=/data/agents/krash-import
source "$R/keys.env"
[ -s "$R/state/last-import-radarr.json" ] || { echo G8_FAIL_no_state; exit 1; }
TITLE=$(python3 -c 'import json;print(json.load(open("/data/agents/krash-import/state/last-import-radarr.json"))["title"])')
K="sudo kubectl --kubeconfig=/etc/rancher/k3s/k3s.yaml"
OUT=$(timeout 60 $K exec -n media deploy/bazarr -- python3 -c '
import json,sys,urllib.parse,urllib.request
key=sys.argv[1]; title=sys.argv[2]
u="http://jellyfin:8096/Items?Recursive=true&IncludeItemTypes=Movie&SearchTerm="+urllib.parse.quote(title)+"&api_key="+key
d=json.loads(urllib.request.urlopen(u,timeout=25).read().decode())
n=d.get("TotalRecordCount",0)
print("JELLYFIN_HITS",n)
assert n>=1, "movie not found in jellyfin"
' "$KEY_JELLYFIN" "$TITLE" 2>&1) || { echo "G8_FAIL: $OUT"; exit 1; }
echo "$OUT" | grep -q "JELLYFIN_HITS" || { echo "G8_FAIL2: $OUT"; exit 1; }
echo G8_OK
