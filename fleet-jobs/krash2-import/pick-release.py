#!/usr/bin/env python3
"""Replace a stuck download with the best sane release for a movie.

Usage: pick-release.py <movieId>
- removes the movie's queue items from the client and blocklists them
- lists releases, filters (not rejected, enough seeders, size < 30GB)
- grabs the best-scoring one
"""
import json
import re
import sys
import urllib.parse as up
import urllib.request as u

MID = int(sys.argv[1])
RK = re.search(r"<ApiKey>([^<]+)</ApiKey>", open("/data/media/config/radarr/config.xml").read()).group(1)
B = "http://127.0.0.1:7878/api/v3/"


def c(p, b=None, m="GET"):
    r = u.Request(
        B + p,
        data=json.dumps(b).encode() if b is not None else None,
        method=m,
        headers={"X-Api-Key": RK, "Content-Type": "application/json"},
    )
    return json.loads(u.urlopen(r, timeout=300).read() or b"{}")


for r in c("queue?includeUnknownMovieItems=true").get("records", []):
    if r.get("movieId") == MID:
        # skipRedownload=true is REQUIRED: without it Radarr instantly re-searches
        # and may re-grab the same oversized release you just killed.
        c("queue/%d?removeFromClient=true&blocklist=true&skipRedownload=true" % r["id"], m="DELETE")
        print("removed + blocklisted queue item:", r["id"])

rels = c("release?movieId=%d" % MID)
cands = []
for r in rels:
    if r.get("rejected"):
        continue
    sz = r.get("size") or 0
    sd = r.get("seeders") or 0
    qn = ((r.get("quality") or {}).get("quality") or {}).get("name", "")
    if sz > 30e9 or sd < 3:
        continue
    pref = 3 if "BluRay-1080p" in qn else 2 if "1080p" in qn else 1
    cands.append((sd, pref, -sz, r))

cands.sort(key=lambda x: (x[0], x[1], x[2]), reverse=True)
for x in cands[:8]:
    r = x[3]
    print("%3d seeders | %5.1f GB | %-14s | %s" % (x[0], (r.get("size") or 0) / 1e9, ((r.get("quality") or {}).get("quality") or {}).get("name", ""), r.get("title", "")[:66]))

if cands:
    best = cands[0][3]
    g = c("release", {"guid": best["guid"], "indexerId": best["indexerId"]}, "POST")
    print("GRABBED:", best.get("title", "")[:80])
else:
    print("no acceptable releases found")
