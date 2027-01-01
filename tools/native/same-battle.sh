#!/usr/bin/env bash
# tools/native/same-battle.sh -- fight one scripted battle twice, on the scripts alone and with the
# C++ library (native/README.md), and check that both are the same battle bit for bit: every man's
# position on every tick, and his facing, health and the like on every twentieth.
#
# Build the library first (tools/native/build.sh). Exits 1 if the battles differ, naming the first
# tick where they do.
#
# Usage:
#   tools/native/same-battle.sh <input-script> <last-tick>
#
#   <input-script>  Repo-relative or res:// path to a demos/inputs/*.json script.
#   <last-tick>     The tick to fight to.
#
# Environment: as tools/demo/dump-state.sh, which it runs.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

if [ "$#" -ne 2 ]; then
  sed -n '2,/^set /{/^set /d;s/^# \{0,1\}//;p}' "$0"
  exit 2
fi
# The recorder fights its own default battle when it finds no script, which would pass for this one.
INPUT="${1#res://}"
INPUT="$PROJECT_ROOT/${INPUT#"$PROJECT_ROOT"/}"
if [ ! -f "$INPUT" ]; then
  echo "ERROR: no input script at $INPUT" >&2
  exit 2
fi
OUT="$(mktemp -d "${TMPDIR:-/tmp}/sparta-same-battle.XXXXXX")"
trap 'rm -rf "$OUT"' EXIT

# Fight it with SPARTA_NATIVE=$1 into $OUT/$1, and say how long that took.
fight() {
  local dir="$OUT/$1" began=$SECONDS
  mkdir -p "$dir"
  # Godot is a native program: on Windows hand it a path it can open, not an MSYS one.
  if command -v cygpath >/dev/null 2>&1; then
    dir="$(cygpath -m "$dir")"
  fi
  if ! SPARTA_NATIVE="$1" "$PROJECT_ROOT/tools/demo/dump-state.sh" "$2" "$3" "$dir" \
      >"$OUT/$1.log" 2>&1; then
    cat "$OUT/$1.log" >&2
    exit 1
  fi
  local loaded=0
  if grep -qF '[native] the C++ library is loaded' "$OUT/$1.log"; then loaded=1; fi
  if [ "$loaded" != "$1" ]; then
    cat "$OUT/$1.log" >&2
    echo "ERROR: with SPARTA_NATIVE=$1, the library was$([ "$loaded" = 1 ] || echo " not") in use." >&2
    echo "       Run tools/native/build.sh to build it, or to build it again." >&2
    exit 1
  fi
  echo "SPARTA_NATIVE=$1: $((SECONDS - began)) s"
}

fight 0 "$1" "$2"
fight 1 "$1" "$2"

ticks="$(wc -l < "$OUT/0/hash_stream.jsonl" | tr -d ' ')"
if [ "$ticks" -lt "$2" ]; then
  echo "ERROR: only $ticks ticks were fought, not $2." >&2
  exit 1
fi
if ! diff "$OUT/0/hash_stream.jsonl" "$OUT/1/hash_stream.jsonl" >"$OUT/differs"; then
  echo "ERROR: the library fights another battle. The first tick that differs:" >&2
  sed -n '2,3p' "$OUT/differs" >&2
  exit 1
fi
echo "The same battle, bit for bit, on all $ticks ticks."
