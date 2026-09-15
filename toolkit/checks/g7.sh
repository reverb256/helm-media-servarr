#!/usr/bin/env bash
R=/data/agents/krash-import
source "$R/keys.env"
K="sudo kubectl --kubeconfig=/etc/rancher/k3s/k3s.yaml"
V=$($K get deploy qbittorrent -n media -o jsonpath='{.spec.template.spec.volumes[*].name}')
case " $V " in *" krash2 "*) echo G7_FAIL_qbt_vol; exit 1;; esac
V=$($K get deploy jellyfin -n media -o jsonpath='{.spec.template.spec.volumes[*].name}')
case " $V " in *" krash2-alt "*) echo G7_FAIL_jf_vol; exit 1;; esac
for d in qbittorrent jellyfin; do
  a=$($K get deploy "$d" -n media -o jsonpath='{.status.availableReplicas}' 2>/dev/null)
  [ "$a" = "1" ] || { echo "G7_FAIL_pod_$d=$a"; exit 1; }
done
OUT=$(timeout 60 $K exec -n media deploy/bazarr -- python3 -c '
import json,sys,urllib.request
ks,kr,kj=sys.argv[1],sys.argv[2],sys.argv[3]
def get(base,key,path,hdr="X-Api-Key"):
    req=urllib.request.Request(base+path,headers={hdr:key})
    return json.loads(urllib.request.urlopen(req,timeout=20).read().decode())
rf=[r["path"] for r in get("http://sonarr:8989",ks,"/api/v3/rootfolder")]
assert rf==["/tv"], "sonarr roots: "+str(rf)
rf=[r["path"] for r in get("http://radarr:7878",kr,"/api/v3/rootfolder")]
assert rf==["/movies"], "radarr roots: "+str(rf)
vf=get("http://jellyfin:8096",kj,"/Library/VirtualFolders",hdr="X-Emby-Token")
movies=[v for v in vf if v["Name"]=="Movies"][0]
locs=movies.get("Locations",[])
assert "/data/media/krash2" not in locs, "stale jellyfin path: "+str(locs)
assert len(locs)==len(set(locs)), "duplicate jellyfin paths: "+str(locs)
print("API_OK")
' "$KEY_SONARR" "$KEY_RADARR" "$KEY_JELLYFIN" 2>&1) || { echo "G7_FAIL_api: $OUT"; exit 1; }
echo "$OUT" | grep -q API_OK || { echo "G7_FAIL_api2: $OUT"; exit 1; }
echo G7_OK
