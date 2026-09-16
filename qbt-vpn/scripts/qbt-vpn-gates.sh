#!/usr/bin/env bash
# unlazy gate runner — qbittorrent behind ExpressVPN (netguard pair pod, nexus).
# Usage: bash qbt-vpn-gates.sh K1..K8   (prints K<n>_OK on success, exits nonzero otherwise)
set -uo pipefail
G="${1:?gate id K1..K8 required}"
NS=media
HOME_IP=24.77.89.198

pod() { kubectl -n "$NS" get pods -l app=qbittorrent -o jsonpath='{.items[0].metadata.name}' 2>/dev/null; }
xp()  { kubectl -n "$NS" exec "$(pod)" -c expressvpn -- bash -c "$1" 2>/dev/null; }
qbt() { kubectl -n "$NS" exec "$(pod)" -c qbittorrent -- sh -c "$1" 2>/dev/null; }

case "$G" in
K1)
  P=$(pod); [ -n "$P" ] || { echo "K1_FAIL no-pod"; exit 1; }
  R=$(kubectl -n "$NS" get pod "$P" -o jsonpath='{.status.containerStatuses[*].ready}')
  [ "$R" = "true true true" ] || { echo "K1_FAIL ready=$R"; exit 1; }
  S=$(xp 'timeout 8 expressvpnctl get connectionstate | head -1')
  case "$S" in *Connected*) :;; *) echo "K1_FAIL state=$S"; exit 1;; esac
  RT=$(xp 'ip route show | grep -cE "0\.0\.0\.0/1 via .*dev tun"')
  [ "$RT" -ge 1 ] 2>/dev/null || { echo "K1_FAIL routes=$RT"; exit 1; }
  echo "K1_OK";;
K2)
  J=$(qbt 's6-setuidgid abc curl -s --max-time 20 https://ipinfo.io/json')
  IP=$(echo "$J" | grep -oE '"ip": *"[^"]*"' | cut -d'"' -f4)
  CITY=$(echo "$J" | grep -oE '"city": *"[^"]*"' | cut -d'"' -f4)
  { [ -n "$IP" ] && [ "$IP" != "$HOME_IP" ] && [ "$CITY" = "Chicago" ]; } || { echo "K2_FAIL ip=$IP city=$CITY"; exit 1; }
  echo "K2_OK ip=$IP ($CITY)";;
K3)
  # Insurance: whatever happens (including a kill mid-check), attempt reconnect on exit.
  trap 'xp "timeout 60 expressvpnctl --timeout 55 connect usa-chicago >/dev/null 2>&1" 2>/dev/null || true' EXIT
  xp 'expressvpnctl disconnect >/dev/null 2>&1'
  # Steady-state fail-closed check: poll up to 60s for internet egress to die
  # (egress alive after the full window = real leak, strict FAIL); then poll up to 40s
  # for LAN to reach a steady 200/301/302 (transient transition windows are tolerated).
  OFF=000
  for i in $(seq 1 12); do
    sleep 5
    T=$(qbt 's6-setuidgid abc curl -s -o /dev/null -w "%{http_code}" --max-time 8 https://1.1.1.1/')
    case "$T" in 000|"") OFF=000; break;; esac
    OFF=$T
  done
  case "$OFF" in 000|"") :;; *) echo "K3_LEAK http=$OFF"; xp 'timeout 60 expressvpnctl --timeout 55 connect usa-chicago >/dev/null 2>&1'; exit 1;; esac
  LAN=000
  for i in $(seq 1 8); do
    LAN=$(qbt 's6-setuidgid abc curl -s -o /dev/null -w "%{http_code}" --max-time 8 http://sonarr.media.svc.cluster.local:8989/')
    case "$LAN" in 200|301|302) break;; esac
    sleep 5
  done
  case "$LAN" in 200|301|302) :;; *) echo "K3_FAIL lan=$LAN"; xp 'timeout 60 expressvpnctl --timeout 55 connect usa-chicago >/dev/null 2>&1'; exit 1;; esac
  xp 'timeout 60 expressvpnctl --timeout 55 connect usa-chicago >/dev/null 2>&1'
  OK=0
  for i in $(seq 1 15); do sleep 12
    T=$(qbt 's6-setuidgid abc curl -s -o /dev/null -w "%{http_code}" --max-time 10 https://1.1.1.1/')
    case "$T" in 200|301) OK=1; break;; esac
  done
  [ "$OK" = 1 ] || { echo "K3_FAIL reconnect-egress"; exit 1; }
  echo "K3_OK";;
K4)
  A=$(qbt 's6-setuidgid abc curl -s -o /dev/null -w "%{http_code}" --max-time 10 http://sonarr.media.svc.cluster.local:8989/')
  case "$A" in 200|301|302) :;; *) echo "K4_FAIL sonarr=$A"; exit 1;; esac
  D=$(qbt 'getent hosts sonarr.media.svc.cluster.local | wc -l')
  [ "$D" -ge 1 ] 2>/dev/null || { echo "K4_FAIL dns"; exit 1; }
  echo "K4_OK";;
K5)
  R1=$(curl -sk --max-time 12 --resolve qb.media.lan:443:10.1.1.120 -o /dev/null -w '%{http_code}' https://qb.media.lan/)
  case "$R1" in 200|301|302) :;; *) echo "K5_FAIL rp=$R1"; exit 1;; esac
  R2=$(kubectl -n "$NS" exec deploy/sonarr -- s6-setuidgid abc curl -s -o /dev/null -w '%{http_code}' --max-time 10 http://qbittorrent:8082 2>/dev/null)
  case "$R2" in 200|301|302) :;; *) echo "K5_FAIL svc=$R2"; exit 1;; esac
  echo "K5_OK rp=$R1 svc=$R2";;
K6)
  LOGIP=$(qbt 'grep "Detected external IP" /config/qBittorrent/logs/qbittorrent.log | tail -1' | grep -oE '[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+')
  { [ -n "$LOGIP" ] && [ "$LOGIP" != "$HOME_IP" ]; } || { echo "K6_FAIL logip=$LOGIP"; exit 1; }
  C=$(qbt 'if command -v ss >/dev/null 2>&1; then ss -tn | grep -c "100\.64\.100"; elif command -v netstat >/dev/null 2>&1; then netstat -tn | grep -c "100\.64\.100"; else echo 0; fi')
  [ "$C" -ge 1 ] 2>/dev/null || { echo "K6_FAIL conns=$C logip=$LOGIP"; exit 1; }
  echo "K6_OK ip=$LOGIP peer-conns=$C";;
K7)
  A=$(kubectl -n argocd get app media-stack -o jsonpath='{.status.sync.status}/{.status.health.status}' 2>/dev/null)
  [ "$A" = "Synced/Healthy" ] || { echo "K7_FAIL argocd=$A"; exit 1; }
  E=$(kubectl -n "$NS" get endpoints qbittorrent -o jsonpath='{.subsets[0].addresses[0].ip}:{.subsets[0].ports[0].port}' 2>/dev/null)
  [ -n "$E" ] || { echo "K7_FAIL endpoints"; exit 1; }
  echo "K7_OK $E";;
K8)
  Q=/home/j_kro/Work/Projects/arr-k3s-migration/qbt-vpn/README.md
  SK=/home/j_kro/.hermes/skills/infrastructure/arr-media-stack/SKILL.md
  for PAT in netguard rp_filter ExpressVPN; do grep -q "$PAT" "$Q" || { echo "K8_FAIL readme:$PAT"; exit 1; }; done
  for PAT in netguard rp_filter; do grep -q "$PAT" "$SK" || { echo "K8_FAIL skill:$PAT"; exit 1; }; done
  echo "K8_OK";;
*) echo "unknown gate $G"; exit 1;;
esac
