#!/usr/bin/env bash
# Export an offline test build for a Raspberry Pi 5 (Linux arm64).
#
#   tools/export_pi.sh                 # Godot at /Applications/Godot_mono.app
#   GODOT=/path/to/godot tools/export_pi.sh
#
# Needs the Godot 4.7 export templates installed once:
#   Godot editor > Editor > Manage Export Templates > Download and Install.
#
# It is a DEBUG export on purpose: a debug build defaults to the mock backend
# (no Midtrans, no network) and keeps F9 = "mark this order paid". A release
# export would default to the real backend and have no way to pay.
# Output: <repo>/build/pi/sleepy-sun.arm64 (git-ignored).
set -euo pipefail

GODOT="${GODOT:-/Applications/Godot_mono.app/Contents/MacOS/Godot}"
PROJECT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$PROJECT/../../build/pi"

mkdir -p "$OUT"
"$GODOT" --headless --path "$PROJECT" --import >/dev/null 2>&1 || true
"$GODOT" --headless --path "$PROJECT" \
  --export-debug "Raspberry Pi 5 (Linux arm64, offline test)" "$OUT/sleepy-sun.arm64"
chmod +x "$OUT/sleepy-sun.arm64"
echo
ls -lh "$OUT/sleepy-sun.arm64"
echo "Copy it:  scp \"$OUT/sleepy-sun.arm64\" <user>@<pi-address>:~/"
