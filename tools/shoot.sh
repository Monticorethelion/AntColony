#!/usr/bin/env bash
# Usage: tools/shoot.sh <scene res path or ""> <out_dir> <frames csv> [extra user args...]
# Runs the game under a virtual display with real GL rendering and saves screenshots.
# Example: tools/shoot.sh res://scenes/demos/dig.tscn /tmp/shots 60,240 --autoplay
set -e
SCENE="$1"; OUT="$2"; FRAMES="$3"; shift 3 || true
cd "$(dirname "$0")/.."
[ -d .godot ] || godot --headless --path . --import >/dev/null 2>&1 || true
mkdir -p "$OUT"
xvfb-run -a -s "-screen 0 720x1280x24" timeout 300 godot --path . --rendering-driver opengl3 --resolution 720x1280 $SCENE -- --shots="$OUT" --frames="$FRAMES" "$@" 2>&1 \
  | grep -vE "ALSA|alsa|audio|V-Sync|vsync|^\s*at: |^$" || true
ls "$OUT"
