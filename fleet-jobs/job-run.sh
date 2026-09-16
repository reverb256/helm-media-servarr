#!/bin/bash
# Fleet durable job runner. Usage: job-run.sh <job-name>
# See /data/jobs/README.md for conventions.
set -uo pipefail
JOB="${1:?usage: job-run.sh <job-name>}"
D="/data/jobs/$JOB"
MAX_ATTEMPTS=3
mkdir -p "$D/logs"
touch "$D/state.tsv" "$D/worklist"

exec 9>"$D/.lock"
flock -n 9 || { echo "job-run: $JOB already running"; exit 0; }

log(){ echo "$(date -Is) $*" >> "$D/logs/job.log"; }

# optional: refresh worklist (new files, renamed dirs, etc.)
if [ -x "$D/populate.sh" ]; then
  "$D/populate.sh" >> "$D/logs/job.log" 2>&1
fi

get_field(){ awk -F'\t' -v it="$1" -v f="$2" '$4==it{print $f; exit}' "$D/state.tsv"; }
set_state(){ # status attempts item
  local st="$1" at="$2" it="$3" tmp
  tmp=$(mktemp)
  awk -F'\t' -v it="$it" '$4!=it' "$D/state.tsv" > "$tmp" 2>/dev/null || true
  printf '%s\t%s\t%s\t%s\n' "$st" "$at" "$(date -Is)" "$it" >> "$tmp"
  mv "$tmp" "$D/state.tsv"
}

done_c=0; skip_c=0; fail_c=0; retry_c=0
while IFS= read -r item; do
  [ -z "$item" ] && continue
  st=$(get_field "$item" 1)
  case "$st" in
    done)   done_c=$((done_c+1)); continue ;;
    skip)   skip_c=$((skip_c+1)); continue ;;
    failed) fail_c=$((fail_c+1)); continue ;;
  esac
  at=$(get_field "$item" 2); at=${at:-0}
  if [ "$at" -ge "$MAX_ATTEMPTS" ]; then
    set_state failed "$at" "$item"; fail_c=$((fail_c+1))
    log "FAILED(terminal): $item"; continue
  fi
  slug=$(echo "$item" | tr -c 'A-Za-z0-9._-' '_' | cut -c1-120)
  log "start: $item (attempt $((at+1)))"
  "$D/handler.sh" "$item" > "$D/logs/$slug.log" 2>&1
  rc=$?
  if [ "$rc" -eq 0 ]; then
    set_state done "$at" "$item"; done_c=$((done_c+1)); log "done: $item"
  elif [ "$rc" -eq 10 ]; then
    set_state skip "$at" "$item"; skip_c=$((skip_c+1))
    log "skip: $item | $(tail -1 "$D/logs/$slug.log")"
  else
    set_state pending "$((at+1))" "$item"; retry_c=$((retry_c+1))
    log "retry: $item rc=$rc (attempt $((at+1)))"
  fi
done < "$D/worklist"

log "pass end: done=$done_c skip=$skip_c failed=$fail_c retry-pending=$retry_c"
echo "pass end: done=$done_c skip=$skip_c failed=$fail_c retry-pending=$retry_c"

# warn about pending rows no longer in the worklist (worklist drift)
awk -F'\t' '$1=="pending"{print $4}' "$D/state.tsv" | while IFS= read -r it; do
  grep -qxF "$it" "$D/worklist" || log "WARN orphaned pending row (not in worklist): $it"
done

# exit 1 (=> systemd restarts => next pass retries) only while retryable items remain
[ "$retry_c" -gt 0 ] && exit 1
exit 0
