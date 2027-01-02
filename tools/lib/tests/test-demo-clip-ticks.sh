#!/usr/bin/env bash
# Tests demo_clip_ticks: how many battle ticks a clip covers.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
# shellcheck source=../demo-clip-ticks.sh
. "$ROOT/tools/lib/demo-clip-ticks.sh"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
echo '{"steps": []}' > "$WORK/plain.json"
echo '{"covers_ticks": 1200}' > "$WORK/fast.json"

fails=0
expect() {
  if [ "$2" = "$3" ]; then
    echo "ok: $1"
  else
    echo "FAIL: $1: expected '$2', got '$3'" >&2
    fails=$(( fails + 1 ))
  fi
}

expect "60 ticks a second of film" 600 "$(demo_clip_ticks "$WORK" plain.json 30 300)"
expect "a script that changes the speed says how far it goes" 1200 \
  "$(demo_clip_ticks "$WORK" fast.json 30 300)"
expect "a clip this tree does not have" 600 "$(demo_clip_ticks "$WORK" none.json 30 300)"

# A clip that runs the battle faster and does not say so is sampled only in part.
# shellcheck source=../../../website/tools/demo-catalog.sh
. "$ROOT/website/tools/demo-catalog.sh"
for spec in "${DEMOS[@]}"; do
  IFS='|' read -r name source fps frames _rest <<<"$spec"
  if jq -e 'any(.steps[]?; .key == "F8") and (has("covers_ticks") | not)' "$ROOT/$source" > /dev/null; then
    expect "$name runs the battle faster, so it has covers_ticks" yes no
  fi
done

[ "$fails" -eq 0 ] || exit 1
