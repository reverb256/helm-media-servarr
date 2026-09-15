#!/usr/bin/env python3
"""Library import helper (runs inside a python-capable media pod, e.g. bazarr).
Usage: python3 - <sonarr|radarr> <container-folder> <api-key> [--run]
Adds/finds the series/movie, waits for episodes, then drives the ManualImport command.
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
    if not items:
        sys.exit("no files found in folder")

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
        eps = []
        for _ in range(30):
            eps = api(base, key, "GET", f"/api/v3/episode?seriesId={sid}")
            if eps:
                break
            time.sleep(2)
        print("episodes known:", len(eps))
        items = api(base, key, "GET", f"/api/v3/manualimport?folder={q(folder)}&filterExistingFiles=false")
        files = [it for it in items if it.get("seriesId") == sid]
        if not files:
            files = [dict(it, seriesId=sid) for it in items]
            print("forcing seriesId on all items")
        fpayload = []
        for it in files:
            e = {"path": it["path"], "seriesId": sid}
            x = it.get("episodeIds") or [ep.get("id") for ep in (it.get("episodes") or [])]
            ids = [i for i in (x or []) if i]
            if ids:
                e["episodeIds"] = ids
            for k in ("quality", "languages", "releaseType", "seasonNumber"):
                if it.get(k) is not None:
                    e[k] = it[k]
            fpayload.append(e)
        payload = {"name": "ManualImport", "importMode": "move", "files": fpayload}
        print("files to import:", len(fpayload), "with episodeIds:", sum(1 for f in fpayload if "episodeIds" in f))
        if not run:
            print("DRY:", json.dumps(payload)[:700])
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
            sys.exit("import failed: " + json.dumps(st)[:400])
        ser = api(base, key, "GET", f"/api/v3/series/{sid}")
        out = {"ok": True, "app": "sonarr", "id": sid, "title": ser.get("title"), "path": ser.get("path"),
               "episodeFileCount": ser.get("statistics", {}).get("episodeFileCount", 0), "files": len(fpayload)}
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
            print("existing movie:", movie.get("id"), movie.get("path"), "hasFile:", movie.get("hasFile"))
        mid = movie["id"]
        items = api(base, key, "GET", f"/api/v3/manualimport?folder={q(folder)}&filterExistingFiles=false")
        files = [it for it in items if it.get("movieId") == mid]
        if not files:
            files = [dict(it, movieId=mid) for it in items]
            print("forcing movieId on all items")
        fpayload = []
        for it in files:
            e = {"path": it["path"], "movieId": mid}
            for k in ("quality", "languages", "releaseType"):
                if it.get(k) is not None:
                    e[k] = it[k]
            fpayload.append(e)
        payload = {"name": "ManualImport", "importMode": "move", "files": fpayload}
        print("files to import:", len(fpayload))
        if not run:
            print("DRY:", json.dumps(payload)[:700])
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
            sys.exit("import failed: " + json.dumps(st)[:400])
        mv = api(base, key, "GET", f"/api/v3/movie/{mid}")
        out = {"ok": True, "app": "radarr", "id": mid, "title": mv.get("title"), "path": mv.get("path"),
               "hasFile": mv.get("hasFile"), "sizeOnDisk": mv.get("sizeOnDisk"), "files": len(fpayload)}
        print(json.dumps(out))

if __name__ == "__main__":
    main()
