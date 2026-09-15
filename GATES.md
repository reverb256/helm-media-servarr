# GATES.md — *arr Stack Migration to K3s

Source: Docker containers on nexus → K3s HA cluster (forge/nexus/sentry)
Namespace: `media`
Storage: hostPath PVs pointing to existing `/data/media/*` on nexus
Node affinity: All pods pinned to nexus (where data lives)

## Mode: Solo (one ledger, multiple verification gates)

---

## G1: Cluster Readiness
**CHECK:** `kubectl get nodes -o json | python3 -c "import json,sys; d=json.load(sys.stdin); print('Ready' if all(any(c['type']=='Ready' and c['status']=='True' for c in n['status'].get('conditions',[])) for n in d['items'] if n['metadata']['name']!='zephyr') else 'NOT Ready')"`
**EXPECT:** `Ready`
**CWD:** `/home/j_kro/Projects/arr-k3s-migration`

## G2: Storage Applied
**CHECK:** `kubectl get pvc -n media -o json | python3 -c "import json,sys; d=json.load(sys.stdin); bound=[i['metadata']['name'] for i in d['items'] if i['status']['Phase']=='Bound']; print(f'{len(bound)}/{len(d[\"items\"])} Bound')"`
**EXPECT:** regex `(\d+)/(\d+) Bound` where both numbers equal and ≥10

## G3: Core *arr Pods Ready
**CHECK:** `kubectl -n media get pods -l "app in (radarr,sonarr,prowlarr,jackett)" -o json | python3 -c "import json,sys; d=json.load(sys.stdin); ready=[i['metadata']['name'] for i in d['items'] if all(c.get('ready') for c in i['status'].get('containerStatuses',[]))]; print(f'{len(ready)}/{len(d[\"items\"])} Ready')"`
**EXPECT:** regex `(\d+)/(\d+) Ready` where both numbers equal and ≥4

## G4: Transmission Ready with NodePort
**CHECK:** `kubectl -n media get svc transmission -o jsonpath='{.spec.ports[0].nodePort}' && echo "" && kubectl -n media get pods -l app=transmission -o jsonpath='{.items[0].status.phase}'`
**EXPECT:** `31413\nRunning`

## G5: Jellyfin Stack Ready
**CHECK:** `kubectl -n media get pods -l "app in (jellyfin,jellyseerr)" -o json | python3 -c "import json,sys; d=json.load(sys.stdin); ready=[i['metadata']['name'] for i in d['items'] if all(c.get('ready') for c in i['status'].get('containerStatuses',[]))]; print(f'{len(ready)}/{len(d[\"items\"])} Ready')"`
**EXPECT:** regex `(\d+)/(\d+) Ready` where both numbers equal and ≥2

## G6: Bazarr Ready
**CHECK:** `kubectl -n media get pods -l app=bazarr -o jsonpath='{.items[0].status.phase}' && echo "" && kubectl -n media get pods -l app=bazarr -o jsonpath='{.items[0].status.containerStatuses[0].ready}'`
**EXPECT:** `Running\ntrue`

## G7: Tubearchivist Stack Ready
**CHECK:** `kubectl -n media get pods -l "app in (tubearchivist,elasticsearch,redis)" -o json | python3 -c "import json,sys; d=json.load(sys.stdin); ready=[i['metadata']['name'] for i in d['items'] if all(c.get('ready') for c in i['status'].get('containerStatuses',[]))]; print(f'{len(ready)}/{len(d[\"items\"])} Ready')"`
**EXPECT:** regex `(\d+)/(\d+) Ready` where both numbers equal and ≥3

## G8: Ingress Routes Working
**CHECK:** `for h in radarr sonarr prowlarr jackett transmission jellyfin jellyseerr bazarr tubearchivist; do code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 http://$host.media.lan 2>/dev/null || echo "000"); echo "$h: $code"; done | grep -c "200"`
**EXPECT:** `9`

## G9: Data Integrity (config files intact)
**CHECK:** `kubectl -n media exec deploy/radarr -- ls /config/ 2>/dev/null | head -5 && echo "radarr OK" && kubectl -n media exec deploy/sonarr -- ls /config/ 2>/dev/null | head -5 && echo "sonarr OK"`
**EXPECT:** regex `radarr OK\nsonarr OK`

## G10: Docker Containers Stopped
**CHECK:** `ssh nexus "docker ps --format '{{.Names}}' 2>/dev/null | grep -cE 'radarr|sonarr|jackett|transmission|jellyseerr|bazarr|prowlarr|jellyfin|flaresolverr|tubearchivist' || echo 0"`
**EXPECT:** `0`
