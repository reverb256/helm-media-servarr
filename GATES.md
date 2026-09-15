G1: krash2 host mount consolidated onto corrected fstab entry with cluster key and dependent pods restarted  |  CHECK: ssh -o BatchMode=yes j_kro@nexus 'bash /data/agents/krash-import/checks/g1.sh'  |  EXPECT: G1_OK
G2: krash2 share classified into buckets with sizes and report written  |  CHECK: ssh -o BatchMode=yes j_kro@nexus 'bash /data/agents/krash-import/checks/g2.sh'  |  EXPECT: G2_OK
G3: krash-import toolkit and runbook installed with self-checks  |  CHECK: ssh -o BatchMode=yes j_kro@nexus 'bash /data/agents/krash-import/checks/g3.sh'  |  EXPECT: G3_OK
G4: media-only rsync from share to staging is running and staging grows  |  CHECK: ssh -o BatchMode=yes j_kro@nexus 'bash /data/agents/krash-import/checks/g4.sh'  |  EXPECT: G4_OK
G5: sample TV series migrated end to end into tv library and sonarr updated  |  CHECK: ssh -o BatchMode=yes j_kro@nexus 'bash /data/agents/krash-import/checks/g5.sh'  |  EXPECT: G5_OK
G6: sample movie migrated end to end into movies library and radarr updated  |  CHECK: ssh -o BatchMode=yes j_kro@nexus 'bash /data/agents/krash-import/checks/g6.sh'  |  EXPECT: G6_OK
G7: legacy krash2 references removed from arr root folders and qbittorrent and jellyfin deployments  |  CHECK: ssh -o BatchMode=yes j_kro@nexus 'bash /data/agents/krash-import/checks/g7.sh'  |  EXPECT: G7_OK
G8: migrated sample movie appears in jellyfin catalog  |  CHECK: ssh -o BatchMode=yes j_kro@nexus 'bash /data/agents/krash-import/checks/g8.sh'  |  EXPECT: G8_OK
