# krash-import toolkit

Import pipeline for media held on the krash2 Windows box (D:\Downloads, 1.1 TB) into the
canonical *arr libraries on nexus. Sources, not libraries: the Windows boxes are import
sources; the bcache (/data/media/{tv,movies,books}) is the single source of truth.

## Layout

- /data/media/krash2            host mount of krash@10.1.1.79:/D:/Downloads (fstab, cluster key)
- /data/media/downloads/krash2-import   staging (seen in pods as /downloads/krash2-import)
- reports/krash2-classification.md      classification report
- reports/krash2-summary.json           machine-readable summary
- state/last-import-{sonarr,radarr}.json  result of last sample import (gate inputs)
- checks/g*.sh                  gate checks (unlazy ledger: repo arr-k3s-migration/GATES.md)

## Pipeline stages

1. manifest  -> bash krash-import.sh manifest     (SSH cluster key; writes krash2-manifest.csv)
2. classify  -> bash krash-import.sh classify     (buckets + sizes -> reports/)
3. sync      -> bash krash-import.sh sync         (media-only rsync, detached, log: rsync.log)
4. import    -> bash krash-import.sh import sonarr /downloads/krash2-import/<Folder> --run
   (dry run: omit --run; runs inside bazarr pod; drives sonarr/radarr ManualImport API)
5. status    -> bash krash-import.sh status

## Import model

- Staging lives under downloads so both arrs see it (container path /downloads/krash2-import).
- import-item.py adds the series/movie if missing (rootFolderPath /tv | /movies, unmonitored),
  then issues the ManualImport command with importMode=move (same filesystem = instant rename).
- Source files on krash2 stay untouched; prune the Windows drive manually after verification.

## Notes

- Transport: single fstab entry, IdentityFile=id_ed25519_cluster (krash2 auth). The old
  sshfs-krash2.service was retired (see /root/sshfs-krash2.service.disabled-*).
- krash3 (10.1.1.150) is a Windows gaming/dev box with no media; intentionally not wired.
- Full-run after sample validation: rsync completes, then loop `import` over report top_folders.
