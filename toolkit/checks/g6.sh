#!/usr/bin/env bash
R=/data/agents/krash-import
source "$R/keys.env"
[ -s "$R/state/last-import-radarr.json" ] || { echo G6_FAIL_no_state; exit 1; }
read -r MID MPATH < <(python3 -c 'import json;d=json.load(open("/data/agents/krash-import/state/last-import-radarr.json"));print(d["id"],d["path"])')
[ -d "/data/media$MPATH" ] || { echo "G6_FAIL_dir_$MPATH"; exit 1; }
[ -n "$(find "/data/media$MPATH" -type f \( -name '*.mkv' -o -name '*.mp4' -o -name '*.avi' \) -print -quit 2>/dev/null)" ] || { echo G6_FAIL_nofiles; exit 1; }
K="sudo kubectl --kubeconfig=/etc/rancher/k3s/k3s.yaml"
OUT=$(timeout 60 $K exec -n media deploy/bazarr -- python3 -c '
import json,sys,urllib.request
mid=sys.argv[1]; key=sys.argv[2]; want=sys.argv[3]
req=urllib.request.Request("http://radarr:7878/api/v3/movie/"+mid,headers={"X-Api-Key":key})
d=json.loads(urllib.request.urlopen(req,timeout=20).read())
assert d["path"]==want, "path mismatch: "+d["path"]
assert d.get("hasFile") is True, "hasFile false"
print("RADARR_OK")
' "$MID" "$KEY_RADARR" "$MPATH" 2>&1) || { echo "G6_FAIL_api: $OUT"; exit 1; }
echo "$OUT" | grep -q RADARR_OK || { echo "G6_FAIL_api2: $OUT"; exit 1; }
echo G6_OK
