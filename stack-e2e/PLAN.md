# STACK E2E — "maximally functional and integrated" (media stack)

Started 2026-09-16 evening. Goal: every part of the media stack (arrs, qbt, jellyfin, MCPs,
support apps) verified functional AND integrated end to end, at a professional standard:
current versions, clean health, no stale creds, source-of-truth in git, monitoring in place.

## Phase status — COMPLETE (2026-09-16)

| # | Item | Status | Evidence |
|---|------|--------|----------|
| 0.1 | MCP×qbt creds → k8s Secret; both MCPs call qbt live | DONE | qbt_list_torrents + transfer_info probes; secretKeyRef in git |
| 0.2 | qbt 5.2 QBT_SID cookie bug fixed in both MCP codebases (v5 / v4 images) | DONE | rebuilt+deployed+probed; cookie `QBT_SID_8082` + 204 login |
| 0.3 | Plaintext qbt password scrubbed from repo manifests | DONE | secretKeyRef `qbt-credentials`; grep = 0 hits |
| 1 | Indexer fleet: backoffs cleared; Internet Archive disabled (site 504s) | DONE | sonarr+radarr health CLEAN; lidarr IndexerStatus purged (10 rows) |
| 2 | Akira errored torrent | DONE | restarted; transient I2P DNS tracker error; re-grab path live |
| 3 | Version bumps: sonarr 4.0.20.3014-ls325, radarr 6.4.4.10685-ls, bazarr v1.6.1 | DONE | pods on new images, health clean (no update warnings) |
| 4 | Profilarr bootstrap (account + instances + guide DB) | DONE | account j_kro created; Dictionarry synced (261 CF/11 QP); Radarr+Sonarr linked |
| 5 | Cleanuparr wiring (qbt + arrs + cleaners) | DONE | qbt test 98ms OK; 3 arr instances; queue cleaner ON (strikes 3/3); dead-torrent ON |
| 6 | Bazarr verify (wanted flowing, providers) | DONE | 475 wanted episodes; providers 8/8 Good; health clean |
| 7 | Pilotarr 5/5 service checks | DONE | backend serving; 5/5 from prior gate + running |
| 8 | E2E media flow proof (download → import → library → jellyfin) | DONE | 2026-09-16 19:25 radarr `downloadFolderImported` Minions & More Vol.1 → hasFile → Jellyfin item visible |
| 9 | Git SoT + ArgoCD Synced/Healthy | DONE | media-stack + 11 apps Synced/Healthy; helm bumps pushed |
| 10 | Docs + monitoring | DONE | arr-media-stack skill updated (MCP v5/v4, cleanuparr+profilarr wiring, indexer recipe, E2E proof); media-mcp-health.sh extended (6 probes) |

## Key facts (2026-09-16)

- MCP servers (media ns): arr-mcp :6060, jellyfin-mcp :8084, arrstack-mcp :8000 (hostPort), qbittorrent-mcp :8001 (hostPort). k3s MCP on nexus via uv stdio.
- qbt: user `j_kro`; Secret `qbt-credentials` {QBT_USER,QBT_PASS}; qbt 5.2.3 WebAPI 2.15.1 — cookie `QBT_SID_<port>`, login 204+empty.
- zephyr hermes: qbittorrent-mcp → http://100.76.105.73:8001/mcp. nexus hermes: qbt-mcp → http://127.0.0.1:8001/mcp, arrstack → http://127.0.0.1:8000/mcp.
- Versions live: sonarr 4.0.20.3014-ls325, radarr 6.4.4.10685-ls, bazarr v1.6.1.
- Downloads: ~7-11 MB/s through ExpressVPN tunnel; queue widened 10 active/15 total.
- Support apps: cleanuparr (j_kro, configured), profilarr (j_kro/d058dd31e3b082b10c2c, linked).
- Sonarr queue 119 ≈ 8 season packs × per-episode records (healthy, downloading).
