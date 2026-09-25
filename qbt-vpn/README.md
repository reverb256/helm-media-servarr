# qbt-vpn — qbittorrent behind ExpressVPN (pair pod)

**Status: LIVE 2026-09-16.** `media/qbittorrent` on nexus is a 3-container pod. All qbittorrent egress
exits via ExpressVPN (LightwayUdp → usa-chicago). Fail-closed: no tunnel ⇒ no internet egress.

## Architecture

| Container | Role | Key facts |
|---|---|---|
| `expressvpn` | misioslav/expressvpn, **pinned by digest**, official ExpressVPN Linux app 14.2.0.13656 | owns the pod netns; `NETWORK=on` kill switch; `ALLOW_LAN=true`; `LAN_CIDR=10.1.1.0/24,10.42.0.0/16,10.43.0.0/16,192.168.98.0/24`; caps NET_ADMIN+SYS_PTRACE; `/dev/net/tun` hostPath |
| `netguard` | same image, command-override loop (10 s) | **LOAD-BEARING**: makes the environment work (see below) |
| `qbittorrent` | ghcr.io/linuxserver/qbittorrent | shares the netns ⇒ all egress tunnelled; PUID/PGID 1000; webUI 8082, BT 6881 |

No Service/ingress/RP/arr changes: qb service, `qb.media.lan` upstreams, arr integrations untouched.

## Why netguard exists (the two blockers this environment creates)

1. **Strict `rp_filter` in the pod netns kills tunnel replies.** The kill switch sets a
   `blackhole default` route in `table evpnFwdrt` for marked packets; with `rp_filter=1`
   (container default) the kernel's reverse-path check resolves returns against that blackhole
   and drops them → TCP flounders in SYN_RECV (seen at both node and pod conntrack levels).
   → netguard writes `rp_filter=0` on **all** `/proc/sys/net/ipv4/conf/*/rp_filter` (incl.
   `default`, so future `tunX` inherit it) every cycle. Runs `privileged: true` — without it
   the sysctl writes fail (k3s blocks /proc/sys writes for non-privileged containers).
2. **Missing `ESTABLISHED,RELATED` accepts.** The vendor ruleset has none; reply packets can be
   REJECTed by the kill switch's chain layout. → netguard keeps
   `ctstate ESTABLISHED,RELATED -j ACCEPT` at the top of raw/mangle PREROUTING + INPUT/OUTPUT.

Plus: **fail-closed guard** — while no `0.0.0.0/1 via tun*` route exists, netguard REJECTs
uid-1000 (qbittorrent) egress to non-private destinations (LAN/cluster/CGNAT return early).
The app's own `allowSelf` (gid-1000) exemption otherwise permits direct egress while down.

## Operational notes

- **Post-connect settle (~30–60 s):** right after `Connected`, some flows fail; everything
  settles. Torrents retry automatically — no action needed. Restarting the pod always costs
  this window; batch restarts.
- **CODE rotation:** `kubectl -n media create secret generic expressvpn-activation --from-literal=CODE=<new> --dry-run=client -o yaml | kubectl apply -f -` then `kubectl -n media rollout restart deploy/qbittorrent`. Get codes at expressvpn.com → Set up → Other devices (codes are revocable).
- **Check:** `bash scripts/qbt-vpn-gates.sh K1` / ledger `GATES-qbt-vpn.md`.
- **Switch region:** edit `SERVER` env in `live/qbittorrent.yaml` (media-k8s), push.
- **Flip-back (no VPN):** revert `live/qbittorrent.yaml` to the pre-pair 1-container deployment
  via git; delete the secret. Image/digest pinned in the manifest.
- **qbt webUI creds (BSM = source of truth):** username `j_kro`; password = BSM secret
  `qbt-credentials.QBT_PASS` (ESO syncs it to the k8s secret `qbt-credentials`; `gamarr`,
  `arrstack-mcp`, `qbittorrent-mcp` read it from env; cleanuparr's row is set by the
  rotation script). Rotate: `scripts/set-qbt-webui-password.sh` (run from zephyr;
  also converges cleanuparr and the sonarr/radarr in-cluster clients).
  **Config trap (2026-09-25 incident):** qbt runs with `XDG_CONFIG_HOME=/config` and reads
  `/config/qBittorrent/qBittorrent.conf`; a config at the top-level `/config/qBittorrent.conf`
  is never read — every API login fails ("invalid credentials") while the config "looks right".
  If creds are rejected, first check WHICH file qbt actually reads.

## Evidence (2026-09-16)

- egress identity: `104.234.32.65` / Chicago / AS206092; qbt log `Detected external IP: 181.215.65.29`
- live P2P through tunnel: `connection_status=connected`, `dht_nodes≈200`, real download at ~370–510 KB/s; peer sockets established on `100.64.100.6`
- fail-closed observed: disconnect ⇒ qbt internet curl fails (000), LAN 302 intact; reconnect restores
- gates: all 8 met (`gate-check --reverify`, see `GATES-qbt-vpn.md`)

## Files

- `live-qbittorrent.yaml` — canonical manifest (deployed to media-k8s `live/qbittorrent.yaml`)
- `scripts/qbt-vpn-gates.sh` + `GATES-qbt-vpn.md` — verification
- `scripts/set-qbt-webui-password.sh` — WebUI password rotation (BSM → qbt → consumers)
- arr-media-stack skill (`~/.hermes/skills/infrastructure/arr-media-stack`) — updated 2026-09-16
