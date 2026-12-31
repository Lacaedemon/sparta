#!/usr/bin/env bash
# tools/demo/capture-frames.sh — render a scripted-input demo to PNG frames at chosen ticks,
# so a demo can be visually verified (the frame actually shows the intended behaviour), not
# just confirmed to run. See demos/README.md, "Verifying a demo visually".
#
# It drives the live battle through DemoInputRecorder (the same recorder CI uses), and at each
# listed physics tick saves the drawn viewport to a PNG. Capture needs a REAL renderer, so it
# runs WITHOUT --headless using --rendering-driver opengl3 (a window may open locally; that's
# fine). --headless uses the dummy renderer and produces blank/null textures.
#
# Usage:
#   tools/demo/capture-frames.sh <input-script> <ticks> [out-dir]
#
#   <input-script>  Repo-relative or res:// path to a demos/inputs/*.json script.
#   <ticks>         Comma-separated physics ticks, e.g. 10,60,120.
#   [out-dir]       Output dir for the PNGs (default: a temp dir; the path is printed).
#
# Environment:
#   GODOT_BIN   Godot 4.7 binary (default: godot). On Windows, e.g.
#               C:\Users\you\apps\Godot_v4.7-stable_win64_console.exe
#   SPARTA_CAPTURE_FRAMES_TIMEOUT
#               Hard timeout in seconds for the capture run (default 300), so a hung
#               Godot is killed instead of surviving as an orphan.
#
# Example (Windows, from the repo root):
#   GODOT_BIN="C:\Users\you\apps\Godot_v4.7-stable_win64_console.exe" \
#     tools/demo/capture-frames.sh demos/inputs/rout-rally.json 20,90,160 /tmp/frames
#   # then Read /tmp/frames/frame_00020.png … and confirm the units/behaviour are on-screen.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="${PROJECT_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
GODOT_BIN="${GODOT_BIN:-godot}"
CAPTURE_TIMEOUT="${SPARTA_CAPTURE_FRAMES_TIMEOUT:-300}"

# shellcheck source=../lib/run-bounded.sh
. "$SCRIPT_DIR/../lib/run-bounded.sh"
# shellcheck source=../lib/godot-import-lock.sh
. "$SCRIPT_DIR/../lib/godot-import-lock.sh"

if [ "$#" -lt 2 ]; then
  # Print the usage header: every comment line from line 2 down to `set -euo`.
  sed -n '2,/^set /{/^set /d;s/^# \{0,1\}//;p}' "$0"
  exit 2
fi

# An empty user folder, so a saved setting on this PC cannot change what the clip shows.
# shellcheck source=../lib/isolated-user-dir.sh
. "$SCRIPT_DIR/../lib/isolated-user-dir.sh"
isolate_godot_user_dir

INPUT="$1"
TICKS="$2"
OUT_DIR="${3:-}"

# Normalize the input path to res:// so the recorder (running inside the project) can open it.
case "$INPUT" in
  res://*) INPUT_RES="$INPUT" ;;
  /*)      INPUT_RES="res://${INPUT#"$PROJECT_ROOT"/}" ;;   # absolute inside the repo
  *)       INPUT_RES="res://$INPUT" ;;                      # repo-relative
esac

# Import so autoloads / class_name globals (DemoFrames) are registered, unless the last import
# still holds, and never beside another script's import.
godot_import_project "$CAPTURE_TIMEOUT" "$GODOT_BIN" "$PROJECT_ROOT"

export SPARTA_DEMO_INPUT="$INPUT_RES"
export SPARTA_DEMO_FRAMES="$TICKS"
if [ -n "$OUT_DIR" ]; then
  export SPARTA_DEMO_FRAME_DIR="$OUT_DIR"
fi

echo "Rendering $INPUT_RES frames at ticks ${TICKS}..."
# Real renderer (opengl3), NOT --headless — capture needs a drawn frame. The recorder quits
# itself once the last armed frame is saved, so no --quit-after frame count is needed (and a
# frame count is unreliable: an unfocused window throttles rendering, quitting before the run
# reaches the later ticks). The outer timeout is a backstop over the recorder's own in-engine
# safety nets, so a hung run is killed rather than left orphaned.
rc=0
run_bounded "$CAPTURE_TIMEOUT" "$GODOT_BIN" --rendering-driver opengl3 --path "$PROJECT_ROOT" \
  res://tools/demo/DemoInputRecorder.tscn || rc=$?
if run_bounded_timed_out "$rc"; then
  echo "ERROR: frame capture timed out after ${CAPTURE_TIMEOUT}s and was killed (no orphan left behind)." >&2
  exit 1
fi
if [ "$rc" -ne 0 ]; then
  exit "$rc"
fi

if [ -n "$OUT_DIR" ]; then
  echo "Done. Frames in: $OUT_DIR"
else
  echo "Done. Frames written to the temp dir the recorder printed above" \
       "(the '-> …' path on the 'frame capture armed' line); pass a third arg to choose the dir."
fi
