#!/usr/bin/env python3
"""Import ONE staging item into Sonarr or Radarr. Exit: 0 done, 10 skip, 1 retry.

Fixes over the old import-item.py:
- proper candidate picking (normalized exact title + year, not naive first hit)
- always maps files to explicit episodeIds (SxxExx -> episode id), so
  "(2021)"-style filenames can no longer break the import
- loose video files are wrapped into a clean "Title (Year)" folder first
"""
import json
import os
import re
import shutil
import sys
import time
import urllib.parse as up
import urllib.request as u

STAGING = "/data/media/downloads/krash2-import"
SONARR = "http://127.0.0.1:8989"
RADARR = "http://127.0.0.1:7878"
VIDEO = (".mkv", ".mp4", ".avi", ".m4v", ".mov", ".wmv", ".flv", ".webm", ".ts", ".mpg", ".mpeg")


def api_key(cfg):
    return re.search(r"<ApiKey>([^<]+)</ApiKey>", open(cfg).read()).group(1)


SK = api_key("/data/media/config/sonarr/config.xml")
RK = api_key("/data/media/config/radarr/config.xml")


def call(base, k, path, body=None, method="GET", timeout=300):
    req = u.Request(
        base + "/api/v3/" + path,
        data=json.dumps(body).encode() if body is not None else None,
        method=method,
        headers={"X-Api-Key": k, "Content-Type": "application/json"},
    )
    try:
        return json.loads(u.urlopen(req, timeout=timeout).read() or b"{}")
    except u.HTTPError as e:
        return {"_ERR": e.code, "_BODY": e.read().decode()[:300]}


def norm(s):
    return re.sub(r"[^a-z0-9]+", "", (s or "").lower())


def cpath(p):
    """Host path -> path as seen inside the arr containers."""
    return p.replace("/data/media/downloads/", "/downloads/")


def ensure_readable(path):
    """Make a staging item readable/writable for the arr containers (they run
    as non-root service users; Windows-synced files can carry odd masks like 605)."""
    try:
        if os.path.isfile(path):
            os.chmod(path, 0o644)
            return
        for r, ds, fs in os.walk(path):
            try:
                os.chmod(r, 0o755)
            except OSError:
                pass
            for f in fs:
                try:
                    os.chmod(os.path.join(r, f), 0o644)
                except OSError:
                    pass
    except OSError as e:
        print("chmod warn:", e)


def hints(name):
    n = os.path.basename(name.rstrip("/"))
    n = re.sub(r"\.(mkv|mp4|avi|m4v|mov|wmv|flv|webm|ts|mpg|mpeg)$", "", n, flags=re.I)
    n = n.replace("_", " ").replace(".", " ")
    n = re.sub(r"\[[^\]]*\]", " ", n)
    m = re.search(r"\b(19|20)\d{2}\b", n)
    year = int(m.group(0)) if m else None
    base = n[: m.start()] if m else n
    title = re.sub(
        r"\b(S\d{1,2}(E\d{1,2})?|Complete|Season\s*\d+|\d{3,4}p|BluRay|Blu-ray|WEB-?DL|WEB-?Rip|WEBRip|HDRip|BRRip|BDRip|HDTV|REMUX|Extended|PROPER|REPACK|IMAX|Dual|Atmos|"
        r"x264|x265|H\.?264|H\.?265|HEVC|AAC|AC3|DD\+?5|DDP5|YTS|TGx|EVO|CMRG|GalaxyRG|TELESYNC|HC|MULTi|1080p|2160p|720p)\b.*",
        "",
        base,
        flags=re.I,
    )
    title = re.sub(r"\s+", " ", title).strip(" -+([]")
    title = title or n.strip()
    return re.sub(r"\s+", " ", title).strip(), year


def pick_best(cands, title_hint, year_hint):
    th = norm(title_hint)
    if not th:
        return None
    exact = [c for c in cands if norm(c.get("title")) == th]
    if exact:
        if year_hint:
            for c in exact:
                if c.get("year") and abs(c["year"] - year_hint) <= 1:
                    return c
        return exact[0]
    return None


def list_videos(path):
    out = []
    if os.path.isfile(path):
        return [path]
    for root, _dirs, files in os.walk(path):
        for f in files:
            if f.lower().endswith(VIDEO):
                out.append(os.path.join(root, f))
    return out


def wait_command(base, k, cid, tries=80):
    for _ in range(tries):
        st = call(base, k, "command/%d" % cid)
        s = st.get("status") if isinstance(st, dict) else None
        if s in ("completed", "failed", "aborted"):
            return st
        time.sleep(3)
    return {"status": "timeout"}


def wrap_loose_file(filepath, best):
    """Move a loose video (+ sidecars) into a clean Title (Year) folder."""
    stem = re.sub(r"\.(mkv|mp4|avi|m4v|mov|wmv|flv|webm|ts|mpg|mpeg)$", "", filepath, flags=re.I)
    folder = "%s (%s)" % (best["title"].replace("/", " - ").replace(":", " - "), best.get("year") or "")
    folder = re.sub(r"\s+", " ", folder)
    folder = re.sub(r"\s+\(\)$", "", folder).strip()
    dest = os.path.join(STAGING, folder)
    os.makedirs(dest, exist_ok=True)
    os.chmod(dest, 0o755)
    shutil.move(filepath, os.path.join(dest, os.path.basename(filepath)))
    os.chmod(os.path.join(dest, os.path.basename(filepath)), 0o644)
    for f in os.listdir(STAGING):
        fp = os.path.join(STAGING, f)
        if os.path.isfile(fp) and f != os.path.basename(filepath) and os.path.basename(fp).startswith(os.path.basename(stem)):
            shutil.move(fp, os.path.join(dest, f))
            os.chmod(os.path.join(dest, f), 0o644)
    return dest


def do_movie(path):
    name = os.path.basename(path.rstrip("/"))
    title, year = hints(name)
    term = (title + (" %d" % year if year else "")).strip() or name
    lk = call(RADARR, RK, "movie/lookup?term=" + up.quote(term))
    print("term:", term)
    if not isinstance(lk, list):
        print("lookup err:", lk)
        return 1
    print("candidates:", [(c.get("title"), c.get("year")) for c in lk[:6]])
    best = pick_best(lk, title, year)
    if not best and year:
        pref = [
            c
            for c in lk
            if c.get("year") and abs(c["year"] - year) <= 1 and norm(c.get("title")).startswith(norm(title)[:6])
        ]
        best = pref[0] if pref else None
    if not best:
        print("NOMATCH:", title, year)
        return 10
    if os.path.isfile(path):
        path = wrap_loose_file(path, best)
        print("wrapped into:", path)
    mid = best.get("id")
    if not mid:
        res = call(
            RADARR,
            RK,
            "movie",
            {
                "title": best["title"],
                "tmdbId": best["tmdbId"],
                "year": best.get("year"),
                "qualityProfileId": 1,
                "rootFolderPath": "/movies",
                "monitored": False,
                "minimumAvailability": "released",
                "addOptions": {"searchForMovie": False},
            },
            "POST",
        )
        if not res.get("id"):
            print("add failed:", res)
            return 1
        mid = res["id"]
        print("added movie:", mid, res.get("title"))
    items = call(RADARR, RK, "manualimport?folder=%s&filterExistingFiles=false" % up.quote(cpath(path)))
    if not isinstance(items, list):
        print("scan err:", items)
        return 1
    files = [
        {"path": it["path"], "movieId": mid, "quality": it["quality"], "languages": it.get("languages", [])}
        for it in items
    ]
    if not files:
        print("NOFILES")
        return 0
    cmd = call(RADARR, RK, "command", {"name": "ManualImport", "files": files, "importMode": "move", "replaceExistingFiles": True}, "POST")
    if not cmd.get("id"):
        print("command err:", cmd)
        return 1
    st = wait_command(RADARR, RK, cmd["id"])
    print("import status:", st.get("status"))
    if st.get("status") != "completed":
        print("FAILED:", json.dumps(st)[:400])
        return 1
    # verify the import actually landed (commands can complete while skipping files)
    m2 = call(RADARR, RK, "movie/%d" % mid)
    if not (isinstance(m2, dict) and m2.get("hasFile")):
        print("NOT LANDED: command completed but the movie has no file (see arr log)")
        return 1
    print("OK movie:", best["title"])
    return 0


def do_tv(path):
    name = os.path.basename(path.rstrip("/"))
    title, year = hints(name)
    lk = call(SONARR, SK, "series/lookup?term=" + up.quote(title or name))
    print("term:", title or name)
    if not isinstance(lk, list):
        print("lookup err:", lk)
        return 1
    print("candidates:", [(c.get("title"), c.get("year"), c.get("tvdbId")) for c in lk[:6]])
    best = pick_best(lk, title, year)
    if not best:
        print("NOMATCH:", title, year)
        return 10
    sid = best.get("id")
    if not sid:
        res = call(
            SONARR,
            SK,
            "series",
            {
                "tvdbId": best["tvdbId"],
                "title": best["title"],
                "qualityProfileId": 1,
                "rootFolderPath": "/tv",
                "monitored": False,
                "seasonFolder": True,
                "addOptions": {"searchForMissingEpisodes": False},
            },
            "POST",
        )
        if not res.get("id"):
            print("add failed:", res)
            return 1
        sid = res["id"]
        print("added series:", sid, res.get("title"))
    eps = []
    for _ in range(40):
        eps = call(SONARR, SK, "episode?seriesId=%d" % sid)
        if isinstance(eps, list) and eps:
            break
        time.sleep(3)
    if not isinstance(eps, list) or not eps:
        print("episodes not loaded yet")
        return 1
    items = call(SONARR, SK, "manualimport?folder=%s&filterExistingFiles=false" % up.quote(cpath(path)))
    if not isinstance(items, list):
        print("scan err:", items)
        return 1
    files, unmapped = [], 0
    for it in items:
        mm = re.search(r"[Ss](\d{1,2})[Ee](\d{1,2})", it["path"])
        ep = None
        if mm:
            ep = next(
                (e for e in eps if e["seasonNumber"] == int(mm.group(1)) and e["episodeNumber"] == int(mm.group(2))),
                None,
            )
        if ep:
            files.append(
                {
                    "path": it["path"],
                    "seriesId": sid,
                    "episodeIds": [ep["id"]],
                    "quality": it["quality"],
                    "languages": it.get("languages", []),
                }
            )
        else:
            unmapped += 1
    print("mapped: %d unmapped: %d" % (len(files), unmapped))
    if not files:
        print("NOFILES")
        return 0
    cmd = call(SONARR, SK, "command", {"name": "ManualImport", "files": files, "importMode": "move", "replaceExistingFiles": True}, "POST")
    if not cmd.get("id"):
        print("command err:", cmd)
        return 1
    st = wait_command(SONARR, SK, cmd["id"])
    print("import status:", st.get("status"))
    if st.get("status") == "completed":
        print("OK series:", best["title"])
        return 0
    print("FAILED:", json.dumps(st)[:400])
    return 1


def main():
    path = sys.argv[1]
    if not os.path.exists(path):
        print("gone (already moved?)")
        return 0
    vids = list_videos(path)
    if not vids:
        print("NOFILES")
        return 0
    ensure_readable(path)
    is_tv = any(re.search(r"[Ss]\d{1,2}[Ee]\d{1,2}", v) for v in vids)
    if not is_tv:
        nm = os.path.basename(path.rstrip("/"))
        is_tv = bool(re.search(r"(\b[Ss]\d{1,2}\b|\bSeason\s*\d+\b|\bComplete\b|\bS\d{1,2}-S\d{1,2}\b)", nm))
    if os.path.isfile(path):
        is_tv = False
    print("mode:", "tv" if is_tv else "movie", "| videos:", len(vids))
    return do_tv(path) if is_tv else do_movie(path)


if __name__ == "__main__":
    sys.exit(main())
