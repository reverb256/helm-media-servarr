#!/usr/bin/env bash
# fix-mount.sh — consolidate krash2 sshfs onto the corrected fstab entry. Run as j_kro on nexus.
set -uo pipefail
TS=$(date +%Y%m%d-%H%M%S)
R=/data/agents/krash-import
sudo cp /etc/fstab /etc/fstab.bak-krash2-$TS
sudo python3 - <<'PY'
p="/etc/fstab"
lines=open(p).read().splitlines(True)
out=[]
for l in lines:
    if l.startswith("krash@10.1.1.79:"):
        parts=l.split()
        parts[1]="/data/media/krash2"
        parts[3]=parts[3].replace("IdentityFile=/home/j_kro/.ssh/id_ed25519,","IdentityFile=/home/j_kro/.ssh/id_ed25519_cluster,")
        l="  ".join(parts[:4])+" 0 0\n"
    out.append(l)
open(p,"w").write("".join(out))
PY
grep krash /etc/fstab
sudo systemctl daemon-reload
timeout 15 sudo systemctl stop sshfs-krash2.service 2>/dev/null
sleep 1
if mountpoint -q /data/media/krash2; then
  sudo umount /data/media/krash2 2>/dev/null || sudo umount -l /data/media/krash2
fi
sleep 1
sudo systemctl start data-media-krash2.mount 2>/dev/null || sudo mount /data/media/krash2
sleep 2
mountpoint -q /data/media/krash2 || { echo FIX_FAIL_mount; exit 1; }
timeout 15 ls /data/media/krash2/ >/dev/null 2>&1 || { echo FIX_FAIL_read; exit 1; }
sudo systemctl disable sshfs-krash2.service 2>/dev/null
sudo mv /etc/systemd/system/sshfs-krash2.service /root/sshfs-krash2.service.disabled-$TS 2>/dev/null
[ -d /etc/systemd/system/sshfs-krash2.service.d ] && sudo mv /etc/systemd/system/sshfs-krash2.service.d /root/sshfs-krash2.service.d.disabled-$TS
sudo systemctl daemon-reload
sudo systemctl reset-failed 2>/dev/null
K="sudo kubectl --kubeconfig=/etc/rancher/k3s/k3s.yaml"
$K rollout restart deploy/sonarr deploy/radarr deploy/qbittorrent deploy/jellyfin -n media
for d in sonarr radarr qbittorrent jellyfin; do
  $K rollout status deploy/$d -n media --timeout=180s || { echo "FIX_FAIL_rollout_$d"; exit 1; }
done
echo FIX_MOUNT_OK
