# GATES — qbittorrent behind ExpressVPN (netguard pair pod on nexus)
# Mission: media/qbittorrent egresses only via ExpressVPN (LightwayUdp, usa-chicago), fail-closed,
# with cluster/LAN/webUI paths intact. Scope: media-k8s live/qbittorrent.yaml + secret
# expressvpn-activation + netguard sidecar. Flip-back: revert live/qbittorrent.yaml in git.
# NOTE: checker ids are positional (G1..G8); runner args are K1..K8.

G1: pod 3/3 ready; expressvpnctl Connected; split-default routes via tun (LightwayUdp)  |  CHECK: bash /home/j_kro/Work/Projects/arr-k3s-migration/qbt-vpn/scripts/qbt-vpn-gates.sh K1  |  EXPECT: K1_OK
G2: qbt-container egress exits via ExpressVPN Chicago — never the home ISP  |  CHECK: bash /home/j_kro/Work/Projects/arr-k3s-migration/qbt-vpn/scripts/qbt-vpn-gates.sh K2  |  EXPECT: K2_OK
G3: fail-closed — while VPN down qbt internet egress is dead (LAN stays up); reconnect restores egress  |  CHECK: bash /home/j_kro/Work/Projects/arr-k3s-migration/qbt-vpn/scripts/qbt-vpn-gates.sh K3  |  EXPECT: K3_OK  |  TIMEOUT: 300
G4: cluster/DNS reachability from qbt intact (sonarr svc 302 + names resolve)  |  CHECK: bash /home/j_kro/Work/Projects/arr-k3s-migration/qbt-vpn/scripts/qbt-vpn-gates.sh K4  |  EXPECT: K4_OK
G5: webUI paths intact: qb.media.lan via RP + svc from another pod  |  CHECK: bash /home/j_kro/Work/Projects/arr-k3s-migration/qbt-vpn/scripts/qbt-vpn-gates.sh K5  |  EXPECT: K5_OK
G6: live P2P via tunnel: detected external IP ≠ home + peer connections on 100.64.100.x  |  CHECK: bash /home/j_kro/Work/Projects/arr-k3s-migration/qbt-vpn/scripts/qbt-vpn-gates.sh K6  |  EXPECT: K6_OK
G7: media-stack ArgoCD Synced/Healthy + qbittorrent service endpoints present  |  CHECK: bash /home/j_kro/Work/Projects/arr-k3s-migration/qbt-vpn/scripts/qbt-vpn-gates.sh K7  |  EXPECT: K7_OK
G8: docs complete — qbt-vpn/README.md + arr-media-stack skill carry netguard/rp_filter/rotate/flip notes  |  CHECK: bash /home/j_kro/Work/Projects/arr-k3s-migration/qbt-vpn/scripts/qbt-vpn-gates.sh K8  |  EXPECT: K8_OK
