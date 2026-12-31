#!/usr/bin/env bash
# tools/native/build.sh -- build the optional C++ library (native/README.md) for this machine into
# addons/sparta_native/, and have Godot take note of it.
#
# Needs CMake 3.17 or later, a C++17 compiler, Python 3 and git. The first build fetches godot-cpp;
# later ones compile only what changed.
#
# Usage:
#   tools/native/build.sh            Build it.
#   tools/native/build.sh --remove   Take it out again: the game goes back to GDScript alone.
#
# Environment:
#   GODOT_BIN   Godot 4.7 binary (default: godot).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
GODOT_BIN="${GODOT_BIN:-godot}"
ADDON="$PROJECT_ROOT/addons/sparta_native"
BUILD="$PROJECT_ROOT/native/build"

# shellcheck source=../lib/isolated-user-dir.sh
. "$SCRIPT_DIR/../lib/isolated-user-dir.sh"
isolate_godot_user_dir

# Godot lists the extensions it loads in .godot/, and brings that list up to date on an import.
note_in_godot() {
  local log
  log="$(mktemp)"
  if ! "$GODOT_BIN" --headless --import --path "$PROJECT_ROOT" >"$log" 2>&1; then
    cat "$log" >&2
    exit 1
  fi
  rm -f "$log"
}

case "${1:-}" in
  "") ;;
  --remove)
    rm -rf "$ADDON"
    note_in_godot
    echo "Removed. The game runs on GDScript alone."
    exit 0
    ;;
  *)
    sed -n '2,/^set /{/^set /d;s/^# \{0,1\}//;p}' "$0"
    exit 2
    ;;
esac

# Note what it is built from first, so that a source changed while it builds shows as changed. The
# library is not used without its note, so a build that stops half way leaves none.
NOTE="$BUILD/built_from.txt"
mkdir -p "$BUILD"
rm -f "$NOTE" "$ADDON/built_from.txt"
"$GODOT_BIN" --headless --path "$PROJECT_ROOT" -s tools/native/note_sources.gd
if [ ! -s "$NOTE" ]; then
  echo "ERROR: could not note what the library is built from." >&2
  exit 1
fi

# Compile our own files every time: one changed while it was being compiled looks up to date to Make.
touch "$PROJECT_ROOT"/native/src/*.cpp
cmake -S "$PROJECT_ROOT/native" -B "$BUILD" -DCMAKE_BUILD_TYPE=Release
cmake --build "$BUILD" --config Release --parallel
cp "$NOTE" "$ADDON/built_from.txt"
note_in_godot
ls -l "$ADDON"
