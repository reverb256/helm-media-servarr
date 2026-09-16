#!/usr/bin/env python3
"""Reset state rows for worklist items that still contain video files locally.

Those were falsely marked done/skip while the arr scans used the wrong path
(host path instead of container path). Deleting their rows makes the next
job pass re-process exactly them.
"""
import os

S = "/data/media/downloads/krash2-import"
D = "/data/jobs/krash2-import"
VIDEO = (".mkv", ".mp4", ".avi", ".m4v", ".mov", ".wmv", ".flv", ".webm", ".ts", ".mpg", ".mpeg")


def has_video(path):
    if os.path.isfile(path):
        return path.lower().endswith(VIDEO)
    for _r, _d, fs in os.walk(path):
        if any(f.lower().endswith(VIDEO) for f in fs):
            return True
    return False


items = [l for l in open(os.path.join(D, "worklist")).read().splitlines() if l.strip()]
state = os.path.join(D, "state.tsv")
rows = open(state).read().splitlines()
reset = set(it for it in items if has_video(os.path.join(S, it)))
keep = [r for r in rows if not (len(r.split("\t")) == 4 and r.split("\t")[3] in reset)]
open(state, "w").write("\n".join(keep) + ("\n" if keep else ""))
print("reset: %d items" % len(reset))
for it in sorted(reset):
    print("  ", it)
