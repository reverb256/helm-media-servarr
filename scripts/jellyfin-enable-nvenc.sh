#!/usr/bin/env bash
# jellyfin-enable-nvenc.sh — enable NVENC hardware acceleration for Jellyfin (k3s nexus)
# 2026-09-15: GPU (RTX 3060 Ti) shared with peakminer. NVENC is separate silicon — safe.
set -euo pipefail
CFG=/data/media/config/jellyfin/encoding.xml
cp -a "$CFG" "$CFG.bak-$(date +%Y%m%d-%H%M%S)" 2>/dev/null || true

python3 - "$CFG" << 'PYEOF'
import sys
p = sys.argv[1]
s = open(p).read()
s = s.replace("<HardwareAccelerationType>none</HardwareAccelerationType>",
              "<HardwareAccelerationType>nvenc</HardwareAccelerationType>")
if "<string>hevc</string>" not in s:
    s = s.replace("""  <HardwareDecodingCodecs>
    <string>h264</string>
    <string>vc1</string>
  </HardwareDecodingCodecs>""",
"""  <HardwareDecodingCodecs>
    <string>h264</string>
    <string>hevc</string>
    <string>vc1</string>
  </HardwareDecodingCodecs>""")
open(p, "w").write(s)
print("encoding.xml updated")
PYEOF

echo "=== RESULT ==="
grep -E "HardwareAccelerationType|EnableHardwareEncoding|<string>" "$CFG"
