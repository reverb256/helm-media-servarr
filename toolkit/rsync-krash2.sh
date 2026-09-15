#!/usr/bin/env bash
# Media-only sync from krash2 share into staging. Modes: start | status | check
set -uo pipefail
R=/data/agents/krash-import
SRC=/data/media/krash2/
DST=/data/media/downloads/krash2-import/
LOG=$R/rsync.log
PID=$R/rsync.pid
mode="${1:-status}"
case "$mode" in
start)
  mkdir -p "$DST"
  if [ -f "$PID" ] && kill -0 "$(cat "$PID")" 2>/dev/null; then echo "already running pid $(cat "$PID")"; exit 0; fi
  setsid nohup rsync -rlt --partial --timeout=120 --info=progress2 --stats \
    --include='*/' \
    --include='*.mkv' --include='*.mp4' --include='*.avi' --include='*.m4v' --include='*.mov' --include='*.wmv' --include='*.flv' --include='*.webm' --include='*.ts' --include='*.mpg' --include='*.mpeg' \
    --include='*.srt' --include='*.sub' --include='*.ass' --include='*.ssa' --include='*.vtt' \
    --include='*.nfo' \
    --include='*.jpg' --include='*.jpeg' --include='*.png' \
    --include='*.pdf' --include='*.epub' --include='*.mobi' --include='*.azw3' \
    --include='*.mp3' --include='*.flac' --include='*.m4a' \
    --exclude='*' \
    "$SRC" "$DST" > "$LOG" 2>&1 < /dev/null &
  echo $! > "$PID"
  echo "started pid $(cat "$PID")"
  ;;
status)
  if [ -f "$PID" ] && kill -0 "$(cat "$PID")" 2>/dev/null; then echo "RUNNING pid $(cat "$PID")"; else echo "STOPPED"; fi
  tail -c 400 "$LOG" 2>/dev/null
  ;;
check)
  if [ ! -f "$PID" ] || ! kill -0 "$(cat "$PID")" 2>/dev/null; then echo "G4_FAIL not running"; exit 1; fi
  [ -s "$LOG" ] || { echo "G4_FAIL empty log"; exit 1; }
  grep -q "rsync error" "$LOG" && { echo "G4_FAIL rsync error in log"; exit 1; }
  n=$(find "$DST" -maxdepth 1 -mindepth 1 2>/dev/null | head -1)
  [ -n "$n" ] || { echo "G4_FAIL staging empty"; exit 1; }
  m1=$(stat -c %Y "$LOG" 2>/dev/null || echo 0)
  sleep 6
  m2=$(stat -c %Y "$LOG" 2>/dev/null || echo 0)
  [ "$m2" -gt "$m1" ] || { echo "G4_FAIL log stalled"; exit 1; }
  echo "G4_OK running pid $(cat "$PID")"
  ;;
*)
  echo "usage: rsync-krash2.sh start|status|check"; exit 2;;
esac
