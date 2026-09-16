#!/usr/bin/env python3
"""Build the krash2-import worklist from the staging tree.

Rules:
- skip junk dirs/files (flight sims, Windows images, music, adult, etc.)
- top dirs -> item
- "collection" dirs (>=3 subdirs containing video) -> emit each subdir + any
  loose video files inside the collection as items
- loose video files at staging root -> items (handler wraps them into folders)
"""
import os
import re

S = "/data/media/downloads/krash2-import"
W = "/data/jobs/krash2-import/worklist"
VIDEO = (".mkv", ".mp4", ".avi", ".m4v", ".mov", ".wmv", ".flv", ".webm", ".ts", ".mpg", ".mpeg")
JUNK = re.compile(
    r"(Windows 10 Pro|Windows Loader|Telegram Desktop|TurtleBeach|gptgen|rexwxforce|"
    r"Scenery Solutions|Piper PA32|\[FSX\]|Avatar\.3D\.2009|Billy Vaughn|MagicalEgypt|"
    r"Minions\.and\.More|gdp\.)",
    re.I,
)
SUBJUNK = re.compile(r"(sample|screens|subtitle|subs$|proof|artwork|cover|featurette|extras?)", re.I)


def has_video(path):
    for _root, _dirs, files in os.walk(path):
        if any(f.lower().endswith(VIDEO) for f in files):
            return True
    return False


items = []
for e in sorted(os.listdir(S)):
    if JUNK.search(e):
        continue
    p = os.path.join(S, e)
    if os.path.isdir(p):
        subs = [
            d
            for d in sorted(os.listdir(p))
            if os.path.isdir(os.path.join(p, d)) and not SUBJUNK.search(d)
        ]
        if len(subs) >= 3:
            for d in subs:
                items.append(os.path.join(e, d))
            for f in sorted(os.listdir(p)):
                if os.path.isfile(os.path.join(p, f)) and f.lower().endswith(VIDEO):
                    items.append(os.path.join(e, f))
        else:
            items.append(e)
    elif e.lower().endswith(VIDEO):
        items.append(e)

with open(W, "w") as fh:
    fh.write("\n".join(items) + "\n")
print("worklist: %d items" % len(items))
