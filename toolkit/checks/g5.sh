#!/usr/bin/env bash
R=/data/agents/krash-import
source "$R/keys.env"
[ -s "$R/state/last-import-sonarr.json" ] || { echo G5_FAIL_no_state; exit 1; }
read -r SID SPATH < <(python3 -c 'import json;d=json.load(open("/data/agents/krash-import/state/last-import-sonarr.json"));print(d["id"],d["path"])')
[ -d "/data/media$SPATH" ] || { echo "G5_FAIL_dir_$SPATH"; exit 1; }
[ -n "$(find "/data/media$SPATH" -type f -name '*.mkv' -print -quit 2>/dev/null; find "/data/media$SPATH" -type f -name '*.mp4' -print -quit 2>/dev/null)" ] || { echo G5_FAIL_nofiles; exit 1; }
K="sudo kubectl --kubeconfig=/etc/rancher/k3s/k3s.yaml"
OUT=$(timeout 60 $K exec -n media deploy/bazarr -- python3 -c '
import json,sys,urllib.request
sid=sys.argv[1]; key=sys.argv[2]; want=sys.argv[3]
req=urllib.request.Request("http://sonarr:8989/api/v3/series/"+sid,headers={"X-Api-Key":key})
d=json.loads(urllib.request.urlopen(req,timeout=20).read())
assert d["path"]==want, "path mismatch: "+d["path"]
assert d.get("statistics",{}).get("episodeFileCount",0)>=1, "no episode files"
print("SONARR_OK")
' "$SID" "$KEY_SONARR" "$SPATH" 2>&1) || { echo "G5_FAIL_api: $OUT"; exit 1; }
echo "$OUT" | grep -q SONARR_OK || { echo "G5_FAIL_api2: $OUT"; exit 1; }
echo G5_OK
