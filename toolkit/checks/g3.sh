#!/usr/bin/env bash
R=/data/agents/krash-import
for f in pull-manifest.sh classify.py rsync-krash2.sh import-item.py krash-import.sh README.md; do
  [ -s "$R/$f" ] || { echo "G3_FAIL_missing_$f"; exit 1; }
done
for i in 1 2 3 4 5 6 7 8; do [ -x "$R/checks/g$i.sh" ] || { echo "G3_FAIL_check_$i"; exit 1; }; done
for s in "$R"/*.sh "$R"/checks/*.sh; do bash -n "$s" || { echo "G3_FAIL_syntax_$s"; exit 1; }; done
python3 -m py_compile "$R/classify.py" "$R/import-item.py" || { echo G3_FAIL_pycompile; exit 1; }
echo G3_OK
