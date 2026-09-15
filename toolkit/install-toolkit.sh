#!/usr/bin/env bash
# install-toolkit.sh — create /data/agents/krash-import toolkit (idempotent). Run on nexus as j_kro.
set -uo pipefail
R=/data/agents/krash-import
mkdir -p "$R/checks" "$R/reports" "$R/state"

cat > "$R/keys.env" <<'ENVEOF'
# arr API keys for krash-import tooling (host-local, chmod 600)
KEY_SONARR=41c1ec0d7c0e4145884b91ebaad50aa5
KEY_RADARR=e0d1533fc23347d4896f14f165159a40
KEY_LIDARR=33662a32fe364e36babd0dc48d05032f
KEY_READARR=9ac8244f3faa414880ba1b1b9757f46f
KEY_JELLYFIN=037c05a0cfdf4bf582c15e0636589bf6
ENVEOF
chmod 600 "$R/keys.env"

cat > "$R/pull-manifest.sh" <<'PULLEOF'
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
PULLEOF
chmod +x "$R/pull-manifest.sh"

cat > "$R/classify.py" <<'PYEOF'
#!/usr/bin/env python3
"""Classify krash2 manifest into buckets; write report md + summary json."""
import csv, json, os, re, sys

R = "/data/agents/krash-import"
MANIFEST = os.path.join(R, "krash2-manifest.csv")
REPORT = os.path.join(R, "reports", "krash2-classification.md")
SUMMARY = os.path.join(R, "reports", "krash2-summary.json")

VIDEO = {".mkv", ".mp4", ".avi", ".m4v", ".mov", ".wmv", ".flv", ".webm", ".ts", ".mpg", ".mpeg", ".vob"}
SUBS = {".srt", ".sub", ".ass", ".ssa", ".vtt", ".idx"}
META = {".nfo"}
ART = {".jpg", ".jpeg", ".png"}
BOOKS = {".pdf", ".epub", ".mobi", ".azw3", ".cbz", ".cbr"}
MUSIC = {".mp3", ".flac", ".wav", ".m4a", ".aac", ".ogg", ".opus"}
JUNK = {".exe", ".msi", ".zip", ".rar", ".7z", ".iso", ".img", ".bat", ".cmd", ".dll", ".lnk", ".url", ".torrent", ".part", ".tmp", ".log", ".db", ".ini", ".dat", ".sys", ".bin", ".apk", ".crx"}
TV_RE = re.compile(r"[sS]\d{1,2}[eE]\d{1,2}")
SEASON_RE = re.compile(r"season\s*\d+", re.I)
YEAR_RE = re.compile(r"\((19|20)\d{2}\)")

def bucket_for(path: str, ext: str) -> str:
    if ext in JUNK:
        return "junk"
    if TV_RE.search(path) or SEASON_RE.search(path):
        return "tv_episode"
    if ext in VIDEO:
        return "movie" if YEAR_RE.search(path) else "video_other"
    if ext in BOOKS:
        return "books"
    if ext in MUSIC:
        return "music"
    if ext in SUBS:
        return "subs"
    if ext in META:
        return "meta"
    if ext in ART:
        return "art"
    return "other"

def main():
    if not os.path.exists(MANIFEST):
        sys.exit("no manifest at " + MANIFEST)
    files = 0
    bytes_total = 0
    buckets = {}
    tops = {}
    with open(MANIFEST, newline="", encoding="utf-8-sig", errors="replace") as fh:
        rd = csv.reader(fh)
        for row in rd:
            if len(row) < 2:
                continue
            p, ln = row[0], row[1]
            if p == "FullName":
                continue
            p = p.replace("\\", "/")
            try:
                size = int(ln)
            except ValueError:
                size = 0
            ext = os.path.splitext(p)[1].lower()
            b = bucket_for(p, ext)
            files += 1
            bytes_total += size
            buckets.setdefault(b, {"files": 0, "bytes": 0})
            buckets[b]["files"] += 1
            buckets[b]["bytes"] += size
            parts = p.split("/")
            top = parts[1] if len(parts) > 1 else "(root)"
            t = tops.setdefault(top, {"files": 0, "bytes": 0, "tv": 0, "movie": 0})
            t["files"] += 1
            t["bytes"] += size
            if b == "tv_episode":
                t["tv"] += 1
            if b == "movie":
                t["movie"] += 1
    top_list = []
    for name, t in tops.items():
        kind = "tv" if t["tv"] > t["movie"] else ("movie" if t["movie"] > 0 else "other")
        top_list.append({"name": name, "files": t["files"], "bytes": t["bytes"], "kind": kind})
    top_list.sort(key=lambda x: -x["bytes"])
    summary = {"files": files, "bytes_total": bytes_total, "buckets": buckets, "top_folders": top_list[:40]}
    os.makedirs(os.path.dirname(SUMMARY), exist_ok=True)
    with open(SUMMARY, "w") as fh:
        json.dump(summary, fh, indent=1)

    def gb(x):
        return round(x / 2**30, 2)

    lines = ["# krash2 share classification", ""]
    lines.append(f"Files: **{files}**, total: **{gb(bytes_total)} GB**")
    lines.append("")
    lines.append("## Buckets")
    for b in sorted(buckets, key=lambda k: -buckets[k]["bytes"]):
        v = buckets[b]
        lines.append(f"- {b}: {v['files']} files, {gb(v['bytes'])} GB")
    lines.append("")
    lines.append("## Top folders by size")
    for t in top_list[:40]:
        lines.append(f"- [{t['kind']}] {t['name']}: {t['files']} files, {gb(t['bytes'])} GB")
    with open(REPORT, "w") as fh:
        fh.write("\n".join(lines) + "\n")
    print(f"classify done: {files} files, {gb(bytes_total)} GB")
    print("CLASSIFY_OK")

if __name__ == "__main__":
    main()
PYEOF

cat > "$R/rsync-krash2.sh" <<'RSEOF'
#!/usr/bin/env bash
# Media-only sync from krash2 share into staging. Modes: start | status | check
set -uo pipefail
R=/data/agents/krash-import
SRC=/data/media/krash2/
DST=/data/media/downloads/krash2-import/
LOG=$R/rsync.log
PID=$R/rsync.pid
mode="${1:-status}"
case "$mode" in
start)
  mkdir -p "$DST"
  if [ -f "$PID" ] && kill -0 "$(cat "$PID")" 2>/dev/null; then echo "already running pid $(cat "$PID")"; exit 0; fi
  setsid nohup rsync -rlt --partial --timeout=120 --info=progress2 --stats \
    --include='*/' \
    --include='*.mkv' --include='*.mp4' --include='*.avi' --include='*.m4v' --include='*.mov' --include='*.wmv' --include='*.flv' --include='*.webm' --include='*.ts' --include='*.mpg' --include='*.mpeg' \
    --include='*.srt' --include='*.sub' --include='*.ass' --include='*.ssa' --include='*.vtt' \
    --include='*.nfo' \
    --include='*.jpg' --include='*.jpeg' --include='*.png' \
    --include='*.pdf' --include='*.epub' --include='*.mobi' --include='*.azw3' \
    --include='*.mp3' --include='*.flac' --include='*.m4a' \
    --exclude='*' \
    "$SRC" "$DST" > "$LOG" 2>&1 < /dev/null &
  echo $! > "$PID"
  echo "started pid $(cat "$PID")"
  ;;
status)
  if [ -f "$PID" ] && kill -0 "$(cat "$PID")" 2>/dev/null; then echo "RUNNING pid $(cat "$PID")"; else echo "STOPPED"; fi
  tail -c 400 "$LOG" 2>/dev/null
  ;;
check)
  if [ ! -f "$PID" ] || ! kill -0 "$(cat "$PID")" 2>/dev/null; then echo "G4_FAIL not running"; exit 1; fi
  [ -s "$LOG" ] || { echo "G4_FAIL empty log"; exit 1; }
  grep -q "rsync error" "$LOG" && { echo "G4_FAIL rsync error in log"; exit 1; }
  n=$(find "$DST" -maxdepth 1 -mindepth 1 2>/dev/null | head -1)
  [ -n "$n" ] || { echo "G4_FAIL staging empty"; exit 1; }
  m1=$(stat -c %Y "$LOG" 2>/dev/null || echo 0)
  sleep 6
  m2=$(stat -c %Y "$LOG" 2>/dev/null || echo 0)
  [ "$m2" -gt "$m1" ] || { echo "G4_FAIL log stalled"; exit 1; }
  echo "G4_OK running pid $(cat "$PID")"
  ;;
*)
  echo "usage: rsync-krash2.sh start|status|check"; exit 2;;
esac
RSEOF
chmod +x "$R/rsync-krash2.sh"

cat > "$R/import-item.py" <<'IMPEOF'
#!/usr/bin/env python3
"""Library import helper (runs inside a python-capable media pod, e.g. bazarr).
Usage: python3 - <sonarr|radarr> <container-folder> <api-key> [--run]
Finds/creates the series/movie, then drives the manual import (ManualImport command).
"""
import json, sys, time, urllib.parse, urllib.request

def api(base, key, method, path, data=None, timeout=60):
    req = urllib.request.Request(
        base + path, method=method,
        headers={"X-Api-Key": key, "Content-Type": "application/json"},
        data=json.dumps(data).encode() if data is not None else None)
    with urllib.request.urlopen(req, timeout=timeout) as r:
        body = r.read().decode()
        return json.loads(body) if body.strip() else {}

def main():
    app, folder = sys.argv[1], sys.argv[2]
    key = sys.argv[3]
    run = "--run" in sys.argv
    base = {"sonarr": "http://sonarr:8989", "radarr": "http://radarr:7878"}[app]
    root = {"sonarr": "/tv", "radarr": "/movies"}[app]
    qp = api(base, key, "GET", "/api/v3/qualityprofile")[0]["id"]
    name = folder.rstrip("/").split("/")[-1]
    q = urllib.parse.quote
    print("folder:", folder, "name:", name, "qp:", qp)

    items = api(base, key, "GET", f"/api/v3/manualimport?folder={q(folder)}&filterExistingFiles=false")
    print("manualimport items:", len(items))

    if app == "sonarr":
        lk = api(base, key, "GET", f"/api/v3/series/lookup?term={q(name)}")
        if not lk:
            sys.exit("lookup empty for " + name)
        cand = lk[0]
        series = None
        for s in api(base, key, "GET", "/api/v3/series"):
            if s.get("tvdbId") == cand.get("tvdbId"):
                series = s
                break
        if series is None:
            payload = {k: cand.get(k) for k in ("title", "tvdbId", "titleSlug", "images", "seasons", "year", "overview")}
            payload.update({"rootFolderPath": root, "qualityProfileId": qp, "monitored": False,
                            "seasonFolder": True,
                            "addOptions": {"ignoreEpisodesWithFiles": False, "ignoreEpisodesWithoutFiles": False,
                                           "monitor": "none", "searchForMissingEpisodes": False}})
            series = api(base, key, "POST", "/api/v3/series", payload)
            print("added series:", series.get("id"), series.get("path"))
        else:
            print("existing series:", series.get("id"), series.get("path"))
        sid = series["id"]
        items = api(base, key, "GET", f"/api/v3/manualimport?folder={q(folder)}&filterExistingFiles=false")
        files = [it for it in items if it.get("seriesId") == sid] or [it for it in items if it.get("seriesId")]
        if not files:
            sys.exit("no matched files for series " + str(sid))
        for it in files:
            it["seriesId"] = sid
            for k in ("id", "series", "movie", "episodes", "movieFileId"):
                it.pop(k, None)
        payload = {"name": "ManualImport", "importMode": "move",
                   "files": [{k: v for k, v in it.items() if k in ("path", "seriesId", "quality", "languages", "releaseType", "seasonNumber", "episodeIds")} for it in files]}
        if not run:
            print("DRY:", json.dumps(payload)[:600])
            return
        cmd = api(base, key, "POST", "/api/v3/command", payload)
        print("command:", cmd.get("id"), cmd.get("status"))
        st = {}
        for _ in range(60):
            time.sleep(2)
            st = api(base, key, "GET", f"/api/v3/command/{cmd['id']}")
            if st.get("status") in ("completed", "failed"):
                break
        if st.get("status") != "completed":
            sys.exit("import failed: " + json.dumps(st)[:300])
        ser = api(base, key, "GET", f"/api/v3/series/{sid}")
        out = {"ok": True, "app": "sonarr", "id": sid, "title": ser.get("title"), "path": ser.get("path"),
               "episodeFileCount": ser.get("statistics", {}).get("episodeFileCount", 0), "files": len(files)}
        print(json.dumps(out))
    else:
        lk = api(base, key, "GET", f"/api/v3/movie/lookup?term={q(name)}")
        if not lk:
            sys.exit("lookup empty for " + name)
        cand = lk[0]
        movie = None
        for m in api(base, key, "GET", "/api/v3/movie"):
            if m.get("tmdbId") == cand.get("tmdbId"):
                movie = m
                break
        if movie is None:
            payload = {k: cand.get(k) for k in ("title", "tmdbId", "titleSlug", "images", "year", "overview", "runtime", "studio")}
            payload.update({"rootFolderPath": root, "qualityProfileId": qp, "monitored": False,
                            "minimumAvailability": "released", "addOptions": {"searchForMovie": False}})
            movie = api(base, key, "POST", "/api/v3/movie", payload)
            print("added movie:", movie.get("id"), movie.get("path"))
        else:
            print("existing movie:", movie.get("id"), movie.get("path"))
        mid = movie["id"]
        items = api(base, key, "GET", f"/api/v3/manualimport?folder={q(folder)}&filterExistingFiles=false")
        files = [it for it in items if it.get("movieId") == mid] or [it for it in items if it.get("movieId")]
        if not files:
            sys.exit("no matched files for movie " + str(mid))
        for it in files:
            it["movieId"] = mid
            for k in ("id", "series", "movie", "episodes", "movieFileId"):
                it.pop(k, None)
        payload = {"name": "ManualImport", "importMode": "move",
                   "files": [{k: v for k, v in it.items() if k in ("path", "movieId", "quality", "languages", "releaseType")} for it in files]}
        if not run:
            print("DRY:", json.dumps(payload)[:600])
            return
        cmd = api(base, key, "POST", "/api/v3/command", payload)
        print("command:", cmd.get("id"), cmd.get("status"))
        st = {}
        for _ in range(60):
            time.sleep(2)
            st = api(base, key, "GET", f"/api/v3/command/{cmd['id']}")
            if st.get("status") in ("completed", "failed"):
                break
        if st.get("status") != "completed":
            sys.exit("import failed: " + json.dumps(st)[:300])
        mv = api(base, key, "GET", f"/api/v3/movie/{mid}")
        out = {"ok": True, "app": "radarr", "id": mid, "title": mv.get("title"), "path": mv.get("path"),
               "hasFile": mv.get("hasFile"), "sizeOnDisk": mv.get("sizeOnDisk"), "files": len(files)}
        print(json.dumps(out))

if __name__ == "__main__":
    main()
IMPEOF

cat > "$R/krash-import.sh" <<'KIEOF'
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
KIEOF
chmod +x "$R/krash-import.sh"

cat > "$R/checks/g1.sh" <<'G1EOF'
#!/usr/bin/env bash
f=/etc/fstab
grep -Eq "krash@10\.1\.1\.79:/D:/Downloads[[:space:]]+/data/media/krash2" "$f" || { echo G1_FAIL_fstab_path; exit 1; }
grep "krash@10.1.1.79" "$f" | grep -q "id_ed25519_cluster" || { echo G1_FAIL_key; exit 1; }
systemctl is-active --quiet data-media-krash2.mount || { echo G1_FAIL_unit; exit 1; }
mountpoint -q /data/media/krash2 || { echo G1_FAIL_mountpoint; exit 1; }
[ "$(systemctl is-active sshfs-krash2.service 2>/dev/null)" != "active" ] || { echo G1_FAIL_old_svc; exit 1; }
[ "$(systemctl is-active home-j_kro-krash2.automount 2>/dev/null)" != "active" ] || { echo G1_FAIL_old_automount; exit 1; }
timeout 15 ls /data/media/krash2/ >/dev/null 2>&1 || { echo G1_FAIL_read; exit 1; }
K="sudo kubectl --kubeconfig=/etc/rancher/k3s/k3s.yaml"
for d in sonarr radarr qbittorrent jellyfin; do
  a=$($K get deploy "$d" -n media -o jsonpath='{.status.availableReplicas}' 2>/dev/null)
  [ "$a" = "1" ] || { echo "G1_FAIL_pod_$d=$a"; exit 1; }
done
echo G1_OK
G1EOF

cat > "$R/checks/g2.sh" <<'G2EOF'
#!/usr/bin/env bash
R=/data/agents/krash-import
[ -s "$R/reports/krash2-classification.md" ] || { echo G2_FAIL_md; exit 1; }
python3 - <<'PY'
import json
d = json.load(open("/data/agents/krash-import/reports/krash2-summary.json"))
assert d["files"] > 0, "no files"
assert d["bytes_total"] > 0, "no bytes"
assert "tv_episode" in d["buckets"], "missing tv bucket"
assert "movie" in d["buckets"], "missing movie bucket"
assert sum(b["files"] for b in d["buckets"].values()) == d["files"], "bucket sum mismatch"
print("G2_OK")
PY
G2EOF

cat > "$R/checks/g3.sh" <<'G3EOF'
#!/usr/bin/env bash
R=/data/agents/krash-import
for f in pull-manifest.sh classify.py rsync-krash2.sh import-item.py krash-import.sh README.md; do
  [ -s "$R/$f" ] || { echo "G3_FAIL_missing_$f"; exit 1; }
done
for i in 1 2 3 4 5 6 7 8; do [ -x "$R/checks/g$i.sh" ] || { echo "G3_FAIL_check_$i"; exit 1; }; done
for s in "$R"/*.sh "$R"/checks/*.sh; do bash -n "$s" || { echo "G3_FAIL_syntax_$s"; exit 1; }; done
python3 -m py_compile "$R/classify.py" "$R/import-item.py" || { echo G3_FAIL_pycompile; exit 1; }
echo G3_OK
G3EOF

cat > "$R/checks/g4.sh" <<'G4EOF'
#!/usr/bin/env bash
exec bash /data/agents/krash-import/rsync-krash2.sh check
G4EOF

cat > "$R/checks/g5.sh" <<'G5EOF'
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
G5EOF

cat > "$R/checks/g6.sh" <<'G6EOF'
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
G6EOF

cat > "$R/checks/g7.sh" <<'G7EOF'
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
G7EOF

cat > "$R/checks/g8.sh" <<'G8EOF'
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
G8EOF
chmod +x "$R"/checks/g*.sh

cat > "$R/fix-mount.sh" <<'FIXEOF'
#!/usr/bin/env bash
# fix-mount.sh — consolidate krash2 sshfs onto the corrected fstab entry. Run as j_kro on nexus.
set -uo pipefail
TS=$(date +%Y%m%d-%H%M%S)
R=/data/agents/krash-import
sudo cp /etc/fstab /etc/fstab.bak-krash2-$TS
sudo python3 - <<'PY'
p="/etc/fstab"
lines=open(p).read().splitlines(True)
out=[]
for l in lines:
    if l.startswith("krash@10.1.1.79:"):
        parts=l.split()
        parts[1]="/data/media/krash2"
        parts[3]=parts[3].replace("IdentityFile=/home/j_kro/.ssh/id_ed25519,","IdentityFile=/home/j_kro/.ssh/id_ed25519_cluster,")
        l="  ".join(parts[:4])+" 0 0\n"
    out.append(l)
open(p,"w").write("".join(out))
PY
grep krash /etc/fstab
sudo systemctl daemon-reload
timeout 15 sudo systemctl stop sshfs-krash2.service 2>/dev/null
sleep 1
if mountpoint -q /data/media/krash2; then
  sudo umount /data/media/krash2 2>/dev/null || sudo umount -l /data/media/krash2
fi
sleep 1
sudo systemctl start data-media-krash2.mount 2>/dev/null || sudo mount /data/media/krash2
sleep 2
mountpoint -q /data/media/krash2 || { echo FIX_FAIL_mount; exit 1; }
timeout 15 ls /data/media/krash2/ >/dev/null 2>&1 || { echo FIX_FAIL_read; exit 1; }
sudo systemctl disable sshfs-krash2.service 2>/dev/null
sudo mv /etc/systemd/system/sshfs-krash2.service /root/sshfs-krash2.service.disabled-$TS 2>/dev/null
[ -d /etc/systemd/system/sshfs-krash2.service.d ] && sudo mv /etc/systemd/system/sshfs-krash2.service.d /root/sshfs-krash2.service.d.disabled-$TS
sudo systemctl daemon-reload
sudo systemctl reset-failed 2>/dev/null
K="sudo kubectl --kubeconfig=/etc/rancher/k3s/k3s.yaml"
$K rollout restart deploy/sonarr deploy/radarr deploy/qbittorrent deploy/jellyfin -n media
for d in sonarr radarr qbittorrent jellyfin; do
  $K rollout status deploy/$d -n media --timeout=180s || { echo "FIX_FAIL_rollout_$d"; exit 1; }
done
echo FIX_MOUNT_OK
FIXEOF
chmod +x "$R/fix-mount.sh"

cat > "$R/README.md" <<'RMEOF'
# krash-import toolkit

Import pipeline for media held on the krash2 Windows box (D:\Downloads, 1.1 TB) into the
canonical *arr libraries on nexus. Sources, not libraries: the Windows boxes are import
sources; the bcache (/data/media/{tv,movies,books}) is the single source of truth.

## Layout

- /data/media/krash2            host mount of krash@10.1.1.79:/D:/Downloads (fstab, cluster key)
- /data/media/downloads/krash2-import   staging (seen in pods as /downloads/krash2-import)
- reports/krash2-classification.md      classification report
- reports/krash2-summary.json           machine-readable summary
- state/last-import-{sonarr,radarr}.json  result of last sample import (gate inputs)
- checks/g*.sh                  gate checks (unlazy ledger: repo arr-k3s-migration/GATES.md)

## Pipeline stages

1. manifest  -> bash krash-import.sh manifest     (SSH cluster key; writes krash2-manifest.csv)
2. classify  -> bash krash-import.sh classify     (buckets + sizes -> reports/)
3. sync      -> bash krash-import.sh sync         (media-only rsync, detached, log: rsync.log)
4. import    -> bash krash-import.sh import sonarr /downloads/krash2-import/<Folder> --run
   (dry run: omit --run; runs inside bazarr pod; drives sonarr/radarr ManualImport API)
5. status    -> bash krash-import.sh status

## Import model

- Staging lives under downloads so both arrs see it (container path /downloads/krash2-import).
- import-item.py adds the series/movie if missing (rootFolderPath /tv | /movies, unmonitored),
  then issues the ManualImport command with importMode=move (same filesystem = instant rename).
- Source files on krash2 stay untouched; prune the Windows drive manually after verification.

## Notes

- Transport: single fstab entry, IdentityFile=id_ed25519_cluster (krash2 auth). The old
  sshfs-krash2.service was retired (see /root/sshfs-krash2.service.disabled-*).
- krash3 (10.1.1.150) is a Windows gaming/dev box with no media; intentionally not wired.
- Full-run after sample validation: rsync completes, then loop `import` over report top_folders.
RMEOF

echo "=== syntax checks ==="
for s in "$R"/*.sh "$R"/checks/*.sh; do bash -n "$s" && echo "ok $s" || echo "FAIL $s"; done
python3 -m py_compile "$R/classify.py" "$R/import-item.py" && echo "py ok"
echo INSTALL_DONE
