#!/usr/bin/env python3
"""Flatten *.media.lan -> *.lan in the media-rp manifest (server_names + portal links)."""
import re
import pathlib

p = pathlib.Path("/home/j_kro/Work/Projects/arr-k3s-migration/manifests/media-rp.yaml")
s = p.read_text()
original = s

apps = ["sonarr", "radarr", "prowlarr", "bazarr", "jackett", "qb",
        "pilotarr", "jellyseerr", "lidarr", "readarr", "tubearchivist"]

# 1) server_name: add flat name first, keep legacy alias
n_srv = 0
for a in apps:
    old = f"server_name {a}.media.lan;"
    new = f"server_name {a}.lan {a}.media.lan;"
    if old in s:
        s = s.replace(old, new)
        n_srv += 1
# jellyfin already has both names; reorder flat first
old = "server_name jellyfin.media.lan jellyfin.lan;"
new = "server_name jellyfin.lan jellyfin.media.lan;"
if old in s:
    s = s.replace(old, new)
    n_srv += 1

# 2) portal card links -> flat
links_before = len(re.findall(r"https://[a-z]+\.media\.lan/", s))
s = re.sub(r"https://([a-z]+)\.media\.lan/", r"https://\1.lan/", s)
links_after = len(re.findall(r"https://[a-z]+\.media\.lan/", s))

if s != original:
    p.write_text(s)
print(f"server_name updates: {n_srv}/12 (expect 12)")
print(f"portal links flattened: {links_before} -> remaining legacy: {links_after} (expect 0)")
print("--- new server_names ---")
for m in sorted(set(re.findall(r"server_name [^;]+;", s))):
    print(" ", m)
