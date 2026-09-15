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
