#!/usr/bin/env python3
"""Import the tail kino webisodes (E32-E34) with the correct S00 mapping.

TVDB numbering quirk: S00E32 is "What Else Is Going On?" (not a kino file),
so E31..E34 map to S00E33..S00E36 (offset +2 after E30).
"""
import json
import re
import time
import urllib.parse as up
import urllib.request as u

SK = re.search(r"<ApiKey>([^<]+)</ApiKey>", open("/data/media/config/sonarr/config.xml").read()).group(1)
B = "http://127.0.0.1:8989/api/v3/"


def c(p, b=None, m="GET"):
    r = u.Request(
        B + p,
        data=json.dumps(b).encode() if b is not None else None,
        method=m,
        headers={"X-Api-Key": SK, "Content-Type": "application/json"},
    )
    return json.loads(u.urlopen(r, timeout=300).read() or b"{}")


eps = c("episode?seriesId=29")
n2i = {e["episodeNumber"]: e["id"] for e in eps if e["seasonNumber"] == 0}

cp = "/downloads/krash2-import/Stargate Collection (1994-2018)/Stargate Universe Kino S01 (2009- 240p re-webrip)"
its = c("manualimport?folder=%s&filterExistingFiles=false" % up.quote(cp))
ov = {32: 34, 33: 35, 34: 36}  # file number -> S00 episode number

fs = []
for it in its:
    mm = re.search(r"Kino E(\d{2})", it["path"].split("/")[-1])
    if mm and int(mm.group(1)) in ov:
        fs.append(
            {
                "path": it["path"],
                "seriesId": 29,
                "episodeIds": [n2i[ov[int(mm.group(1))]]],
                "quality": it["quality"],
                "languages": it.get("languages", []),
            }
        )
print("files to import:", len(fs))
if fs:
    cmd = c("command", {"name": "ManualImport", "files": fs, "importMode": "move", "replaceExistingFiles": True}, "POST")
    st = {}
    for _ in range(100):
        st = c("command/%d" % cmd["id"])
        if st.get("status") in ("completed", "failed", "aborted"):
            break
        time.sleep(3)
    print("import:", st.get("status"))

ok = [e for e in c("episode?seriesId=29") if e["seasonNumber"] == 0 and "Kino" in (e.get("title") or "") and e.get("hasFile")]
print("kino episodes with files:", len(ok), "/ 34")
