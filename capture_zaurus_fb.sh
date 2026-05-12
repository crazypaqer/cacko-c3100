#!/usr/bin/env bash
set -euo pipefail

HOST="${HOST:-192.168.4.191}"
PASS="${PASS:-zaurus}"
OUTDIR="${1:-artifacts/zaurus-fb-$(date +%Y%m%d-%H%M%S)}"
RAW="$OUTDIR/fb0.rgb565"
PPM="$OUTDIR/screen.ppm"
PNG="$OUTDIR/screen.png"

mkdir -p "$OUTDIR"

SSH_OPTS=(
  -o StrictHostKeyChecking=no
  -o UserKnownHostsFile=/dev/null
  -o ConnectTimeout=8
  -o KexAlgorithms=+diffie-hellman-group1-sha1
  -o HostKeyAlgorithms=+ssh-rsa
  -o PubkeyAcceptedAlgorithms=+ssh-rsa
)

sshpass -p "$PASS" ssh "${SSH_OPTS[@]}" "root@$HOST" \
  'dd if=/dev/fb0 bs=960 count=640 2>/dev/null' > "$RAW"

python3 - "$RAW" "$PPM" <<'PY'
import sys
from pathlib import Path

raw_path = Path(sys.argv[1])
ppm_path = Path(sys.argv[2])
width = 480
height = 640
data = raw_path.read_bytes()
expected = width * height * 2
if len(data) != expected:
    raise SystemExit(f"expected {expected} bytes, got {len(data)}")

out = bytearray()
for i in range(0, len(data), 2):
    px = data[i] | (data[i + 1] << 8)
    r = ((px >> 11) & 0x1F) * 255 // 31
    g = ((px >> 5) & 0x3F) * 255 // 63
    b = (px & 0x1F) * 255 // 31
    out.extend((r, g, b))

ppm_path.write_bytes(f"P6\n{width} {height}\n255\n".encode("ascii") + out)
PY

if command -v sips >/dev/null 2>&1; then
  sips -s format png "$PPM" --out "$PNG" >/dev/null
  echo "$PNG"
else
  echo "$PPM"
fi
