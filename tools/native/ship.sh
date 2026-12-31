#!/usr/bin/env bash
# tools/native/ship.sh -- have the exports of this working copy carry the C++ library
# (native/README.md) for Windows, Linux and macOS.
#
# The committed export presets leave the library out: one built a while ago would fight by old rules,
# and an exported game, which carries no C++ sources, could not tell. So this first checks that each
# library was built from the sources as they are here. The release workflow runs it.
#
# Changes export_presets.cfg and addons/sparta_native/. Do not commit the first.
#
# Usage:
#   tools/native/ship.sh <dir>...    Each holds what tools/native/build.sh made on one system.
#
# Environment:
#   GODOT_BIN   Godot 4.7 binary (default: godot).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
GODOT_BIN="${GODOT_BIN:-godot}"
ADDON="$PROJECT_ROOT/addons/sparta_native"
NOTE="$PROJECT_ROOT/native/build/built_from.txt"
PRESETS="$PROJECT_ROOT/export_presets.cfg"
LEFT_OUT=',addons/sparta_native/*'

if [ "$#" -eq 0 ]; then
  sed -n '2,/^set /{/^set /d;s/^# \{0,1\}//;p}' "$0"
  exit 2
fi

LOG="$(mktemp)"
trap 'rm -f "$LOG"' EXIT
# shellcheck source=../lib/run-bounded.sh
. "$SCRIPT_DIR/../lib/run-bounded.sh"
# shellcheck source=../lib/godot-import-lock.sh
. "$SCRIPT_DIR/../lib/godot-import-lock.sh"
# shellcheck source=../lib/isolated-user-dir.sh
. "$SCRIPT_DIR/../lib/isolated-user-dir.sh"
isolate_godot_user_dir

mkdir -p "$(dirname "$NOTE")" "$ADDON"
rm -f "$NOTE"
"$GODOT_BIN" --headless --path "$PROJECT_ROOT" -s tools/native/note_sources.gd
if [ ! -s "$NOTE" ]; then
  echo "ERROR: could not note what the library should be built from." >&2
  exit 1
fi

found=""
for dir in "$@"; do
  if ! cmp -s "$dir/built_from.txt" "$NOTE"; then
    echo "ERROR: the library in $dir was not built from the sources here." >&2
    exit 1
  fi
  if [ ! "$dir" -ef "$ADDON" ]; then
    cp "$dir"/* "$ADDON/"
  fi
  found+=" $(cd "$dir" && find . -name 'sparta_native.*' -size +0)"
done
for file in linux.x86_64.so windows.x86_64.dll macos.universal.dylib; do
  # Not in $ADDON, where one from an earlier run may lie.
  if [[ "$found" != *"/sparta_native.$file"* ]]; then
    echo "ERROR: no library sparta_native.$file in: $*" >&2
    exit 1
  fi
done

text="$(cat "$PRESETS")"
printf '%s\n' "${text//"$LEFT_OUT"/}" > "$PRESETS"
if grep -qF 'sparta_native' "$PRESETS"; then
  echo "ERROR: $PRESETS still leaves the library out." >&2
  exit 1
fi

# Godot exports an extension only once an import has listed it in .godot/.
# So do not trust the last import, which may be from before the library was put here.
rm -f "$(godot_import_stamp_path "$PROJECT_ROOT")"
if ! GODOT_IMPORT_LOG="$LOG" godot_import_project 900 "$GODOT_BIN" "$PROJECT_ROOT" \
    || ! godot_import_stamped "$PROJECT_ROOT" \
    || ! grep -qF 'sparta_native' "$PROJECT_ROOT/.godot/extension_list.cfg"; then
  cat "$LOG" >&2
  echo "ERROR: Godot does not list the library among its extensions." >&2
  exit 1
fi
echo "The exports of this working copy now carry the library."
