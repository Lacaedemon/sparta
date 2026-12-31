#!/usr/bin/env bash
# tools/native/check-export.sh -- start a battle in an exported Linux game, and check that it runs
# in the C++ library (native/README.md) that was exported beside it.
#
# Usage:
#   tools/native/check-export.sh <exported-game>
set -euo pipefail

if [ "$#" -ne 1 ] || [ ! -x "$1" ]; then
  sed -n '2,/^set /{/^set /d;s/^# \{0,1\}//;p}' "$0"
  exit 2
fi
WORK="$(mktemp -d "${TMPDIR:-/tmp}/sparta-check-export.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
cp "$1" "$WORK/game"
cp "$(dirname "$1")/sparta_native.linux.x86_64.so" "$WORK/"

# An exported game takes no scene on its command line, but it reads an override.cfg beside it.
printf '[application]\nrun/main_scene="res://scenes/Battle.tscn"\n' > "$WORK/override.cfg"
ran=1
(cd "$WORK" && XDG_DATA_HOME="$WORK/data" timeout 120 \
  ./game --headless --fixed-fps 60 --quit-after 200) > "$WORK/log" 2>&1 || ran=0
if [ "$ran" = 0 ] || grep -q 'ERROR' "$WORK/log" \
    || ! grep -qF '[native] the C++ library is loaded' "$WORK/log"; then
  cat "$WORK/log" >&2
  echo "ERROR: the exported game did not fight in the C++ library." >&2
  exit 1
fi
echo "The exported game fights in the C++ library."
