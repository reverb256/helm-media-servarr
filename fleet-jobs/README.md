# Fleet Jobs — durable job framework

Any long-running operation on a fleet host becomes a **job** that survives
reboots, crashes, and interruptions. State lives on disk; every start resumes.

## Layout
    /data/jobs/
      job-run.sh            # generic runner (one per host)
      <job-name>/
        populate.sh         # OPTIONAL: regenerate worklist before each pass
        worklist            # items, one per line (stable names!)
        handler.sh          # processes ONE item: $1 = item
        state.tsv           # status/attempts/ts/item  (append-safe, atomic via mv)
        logs/job.log        # pass log
        logs/<slug>.log     # per-item output

## Systemd template
    /etc/systemd/system/fleet-job@.service
    sudo systemctl enable --now fleet-job@<job-name>

- `enabled` => starts at boot => auto-resume after reboot
- `Restart=on-failure` + `RestartSec=30` => a pass that leaves retryable
  items exits 1 => systemd relaunches => next pass retries them
- when everything is done/skipped/terminal-failed => runner exits 0 => stops

## Handler contract
- exit 0  -> item done (also: no-op like "files already moved")
- exit 10 -> terminal skip (no match / needs human; never retried)
- other   -> retryable failure (retried next pass, max 3 attempts => failed)

## Conventions that make jobs resumable
1. **Idempotent handlers**: re-running an item must be safe. Detect
   "already done" states (files missing, target exists) and exit 0.
2. **Stable item names**: state is keyed by item string. Do not rename
   items that are mid-flight; renaming = new item (re-processed).
3. **populate.sh may be re-run anytime**: it must only append/overwrite
   the worklist with the *current* set; progress lives in state.tsv.
4. One unit instance per job => passes never overlap (plus flock in runner).

## Jobs currently defined
- `krash2-import` — one-time sweep of the krash2 staging tree into
  Sonarr/Radarr (auto classifies TV vs movies, collections expanded to
  sub-items, loose video files wrapped into clean folders first).
