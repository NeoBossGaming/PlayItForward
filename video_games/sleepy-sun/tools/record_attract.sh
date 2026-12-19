#!/usr/bin/env bash
# Record the attract-screen video: real gameplay, played by hand.
#
#   tools/record_attract.sh [scene] [seconds]
#   tools/record_attract.sh res://src/minigames/wind_leaf/wind_leaf.tscn 40
#
# Godot's movie maker runs the scene at a fixed frame rate and writes every
# frame to an AVI. A window opens: play a good run while it records (it ends
# by itself after `seconds`). The AVI is then converted to
# assets/game/attract/demo.ogv, the Theora file the attract screen loops.
# Needs Godot 4.7 and ffmpeg with libtheora.
#
# The video carries no text on purpose. "PLAY TO GIVE" and the rest are drawn
# over it by the attract screen, so the wording can change without recording
# again. Record one run per game and join them if you want a longer loop.
set -euo pipefail

GODOT="${GODOT:-godot}"
SCENE="${1:-res://src/minigames/wind_leaf/wind_leaf.tscn}"
SECONDS_TO_RECORD="${2:-40}"
FPS=30
PROJECT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="$PROJECT/assets/game/attract"
RAW="$(mktemp -d)/attract.avi"

command -v "$GODOT" >/dev/null || [ -x "$GODOT" ] || { echo "Godot not found; set GODOT=" >&2; exit 127; }
command -v ffmpeg >/dev/null || { echo "ffmpeg not found" >&2; exit 127; }

mkdir -p "$OUT_DIR"
"$GODOT" --path "$PROJECT" "$SCENE" --write-movie "$RAW" --fixed-fps "$FPS" \
  --quit-after "$((SECONDS_TO_RECORD * FPS))"
ffmpeg -y -i "$RAW" -an -c:v libtheora -q:v 7 "$OUT_DIR/demo.ogv"
echo "wrote $OUT_DIR/demo.ogv"
