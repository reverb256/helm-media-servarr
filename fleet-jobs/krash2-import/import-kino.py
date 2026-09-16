#!/usr/bin/env python3
"""Import the Stargate Universe Kino webisodes into Sonarr as S00 specials.

Mapping: file "Kino E01" -> S00E02 ... "Kino E34" -> S00E35 (offset +1).
"""
import json
import os
import re
import time
import urllib.parse as up
import urllib.request as u

SONARR = "http://127.0.0.1:8989"
KDIR = (
    "/data/media/downloads/krash2-import/Stargate Collection (1994-2018)/"
    "Stargate Universe Kino S01 (2009- 240p re-webrip)"
)
_cfg = open("/data/media/config/sonarr/config.xml").read()
SK = re.search(r"<ApiKey>([^<]+)</ApiKey>", _cfg).group(1)


def call(p, b=None, m="GET"):
    r = u.Request(
        SONARR + "/api/v3/" + p,
        data=json.dumps(b).encode() if b is not None else None,
        method=m,
        headers={"X-Api-Key": SK, "Content-Type": "application/json"},
    )
    return json.loads(u.urlopen(r, timeout=300).read() or b"{}")


SERIES_ID = 29  # Stargate Universe

eps = call("episode?seriesId=%d" % SERIES_ID)
kino = {
    e["episodeNumber"]: e["id"]
    for e in eps
    if e["seasonNumber"] == 0 and "Kino" in (e.get("title") or "")
}
print("kino episodes on tvdb:", len(kino))

cp = KDIR.replace("/data/media/downloads/", "/downloads/")
items = call("manualimport?folder=%s&filterExistingFiles=false" % up.quote(cp))
print("scan items:", len(items))

files, missing = [], []
for it in items:
    mm = re.search(r"Kino E(\d{2})", os.path.basename(it["path"]))
    if not mm:
        continue
    n = int(mm.group(1)) + 1  # E01 -> S00E02
    eid = kino.get(n)
    if not eid:
        missing.append((os.path.basename(it["path"]), n))
        continue
    files.append(
        {
            "path": it["path"],
            "seriesId": SERIES_ID,
            "episodeIds": [eid],
            "quality": it["quality"],
            "languages": it.get("languages", []),
        }
    )
print("mapped:", len(files), "| unmapped:", len(missing))
for m_ in missing[:6]:
    print("  no episode for:", m_)

if not files:
    raise SystemExit("nothing to import")

cmd = call(
    "command",
    {"name": "ManualImport", "files": files, "importMode": "move", "replaceExistingFiles": True},
    "POST",
)
print("command:", cmd.get("id"))
st = {}
for _ in range(100):
    st = call("command/%d" % cmd["id"])
    if st.get("status") in ("completed", "failed", "aborted"):
        break
    time.sleep(3)
print("import status:", st.get("status"))

eps2 = call("episode?seriesId=%d" % SERIES_ID)
have = [
    e
    for e in eps2
    if e["seasonNumber"] == 0 and "Kino" in (e.get("title") or "") and e.get("hasFile")
]
print("kino episodes with files now:", len(have))
