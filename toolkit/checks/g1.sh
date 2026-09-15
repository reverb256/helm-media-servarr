#!/usr/bin/env bash
f=/etc/fstab
grep -Eq "krash@10\.1\.1\.79:/D:/Downloads[[:space:]]+/data/media/krash2" "$f" || { echo G1_FAIL_fstab_path; exit 1; }
grep "krash@10.1.1.79" "$f" | grep -q "id_ed25519_cluster" || { echo G1_FAIL_key; exit 1; }
systemctl is-active --quiet data-media-krash2.mount || { echo G1_FAIL_unit; exit 1; }
mountpoint -q /data/media/krash2 || { echo G1_FAIL_mountpoint; exit 1; }
[ "$(systemctl is-active sshfs-krash2.service 2>/dev/null)" != "active" ] || { echo G1_FAIL_old_svc; exit 1; }
[ "$(systemctl is-active home-j_kro-krash2.automount 2>/dev/null)" != "active" ] || { echo G1_FAIL_old_automount; exit 1; }
timeout 15 ls /data/media/krash2/ >/dev/null 2>&1 || { echo G1_FAIL_read; exit 1; }
K="sudo kubectl --kubeconfig=/etc/rancher/k3s/k3s.yaml"
for d in sonarr radarr qbittorrent jellyfin; do
  a=$($K get deploy "$d" -n media -o jsonpath='{.status.availableReplicas}' 2>/dev/null)
  [ "$a" = "1" ] || { echo "G1_FAIL_pod_$d=$a"; exit 1; }
done
echo G1_OK
