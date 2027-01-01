#!/usr/bin/env bash
# Self-contained unit test for tools/lib/demo-defect-metrics.sh -- exercises the cases
# its functions' own header comments claim to handle, without needing a Godot binary
# or the real catalog:
#
# demo_clip_script_source():
#   1. type=input row: always returns its own scripted-input path.
#   2. type=replay row WITH a <source-without-.json>.defects.json sidecar present in
#      the tree: returns that sidecar's path.
#   3. type=replay row with no sidecar: returns nothing.
#   4. type=replay row whose SOURCE does not end in .json: returns nothing, even when
#      a sidecar-shaped file sits at SOURCE + ".defects.json" -- guards the ${SOURCE%.json}
#      no-op that would otherwise build a bogus path instead of reporting no sidecar.
#
# demo_sidecar_shape_ok():
#   accepted  -- {}, {"_comment":"x"} (an unrelated key), {"expect":[]},
#                {"defect_exemptions":{}}
#   rejected  -- [], "s", malformed JSON, and expect/defect_exemptions present with
#                the wrong type
#
# demo_defect_verdict(), with a stub analyzer printing a fixed verdict line:
#   "clean" when every verdict passes; a failing verdict named "metric (uidN)"; a verdict that
#   passes with a warning (a drill stalled at the clip's end) named "metric (uidN) [warn]",
#   after any failures.
#
# tools/ci/website-demo-defect-delta.sh's row verdict for a PR side that adds no failure:
#   a warning never enters the regression set; a warning the base side lacks reads "new
#   warning"; one the base side has too reads "warning (also on base)"; failures the base side
#   has too, with no new warning, read "pre-existing defects only".
#
# The same script's note on a new failure: the worst value, its threshold, the ticks at which it was
# worst and first past the threshold where the analyzer gives them, and the merge-base's value.
#
# tools/ci/website-demo-defect-sweep.sh's report, over a three-clip stub catalog: a warn-only
# clip counts clean in SWEEP-SUMMARY and is listed as a warning; a clip with a failure and a
# warning, and one with a failure only, count as defects.
#
# Needs `jq` on PATH (the same dependency check.sh's demo_defects check itself makes); the
# jq-dependent cases skip with a clear message rather than failing when it is absent.
#
# Builds a fake tree in a temp dir with a throwaway DEMOS array, so a real catalog or
# real demo files are never touched.
#
# Run by tools/check.sh's shell_tests check, alongside every other tools/lib/tests/test-*.sh.
#
# Usage: tools/lib/tests/test-demo-defect-metrics.sh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../demo-defect-metrics.sh
. "$SCRIPT_DIR/../demo-defect-metrics.sh"

# A template is required for BSD mktemp (macOS) -- unlike GNU mktemp, it
# doesn't default to one when called as `mktemp -d` with no arguments.
TREE="$(mktemp -d "${TMPDIR:-/tmp}/demo-defect-metrics.XXXXXX")"
trap 'rm -rf "$TREE"' EXIT

mkdir -p "$TREE/demos/inputs"
: > "$TREE/demos/inputs/scripted.json"
: > "$TREE/demos/with_sidecar.json"
: > "$TREE/demos/with_sidecar.defects.json"
: > "$TREE/demos/no_sidecar.json"
: > "$TREE/demos/no_ext_replay"
: > "$TREE/demos/no_ext_replay.defects.json"

DEMOS=(
  "scripted_clip|demos/inputs/scripted.json|30|100|640|input"
  "sidecar_clip|demos/with_sidecar.json|30|100|640|replay"
  "bare_clip|demos/no_sidecar.json|30|100|640|replay"
  "no_ext_clip|demos/no_ext_replay|30|100|640|replay"
)

FAILURES=0

assert_eq() {
  local label="$1" want="$2" got="$3"
  if [ "$want" != "$got" ]; then
    printf 'FAIL %s: want %q got %q\n' "$label" "$want" "$got" >&2
    FAILURES=$((FAILURES + 1))
  else
    printf 'ok %s\n' "$label"
  fi
}

assert_eq "input row returns its own script" \
  "$TREE/demos/inputs/scripted.json" \
  "$(demo_clip_script_source "scripted_clip" "$TREE")"

assert_eq "replay row WITH sidecar returns the sidecar" \
  "$TREE/demos/with_sidecar.defects.json" \
  "$(demo_clip_script_source "sidecar_clip" "$TREE")"

assert_eq "replay row with NO sidecar returns empty" \
  "" \
  "$(demo_clip_script_source "bare_clip" "$TREE")"

assert_eq "replay row whose SOURCE does not end in .json returns empty, even with a sidecar-shaped file present" \
  "" \
  "$(demo_clip_script_source "no_ext_clip" "$TREE")"

if ! command -v jq >/dev/null 2>&1; then
  echo "jq not found -- skipping the demo_sidecar_shape_ok(), demo_defect_verdict(), delta and sweep assertions." >&2
else
  SHAPE_FILE="$TREE/shape-under-test.json"

  # assert_shape <label> <want: ok|reject> <json-body>
  assert_shape() {
    local label="$1" want="$2" body="$3" got="reject"
    printf '%s' "$body" > "$SHAPE_FILE"
    if demo_sidecar_shape_ok "$SHAPE_FILE"; then
      got="ok"
    fi
    assert_eq "$label" "$want" "$got"
  }

  # Accepted shapes.
  assert_shape "empty object is a valid (all-optional) sidecar" ok '{}'
  assert_shape "an unrelated top-level key is tolerated" ok '{"_comment":"x"}'
  assert_shape "expect as an (empty) array is valid" ok '{"expect":[]}'
  assert_shape "defect_exemptions as an (empty) object is valid" ok '{"defect_exemptions":{}}'

  # Rejected shapes.
  assert_shape "a top-level array is not a valid sidecar" reject '[]'
  assert_shape "a top-level string is not a valid sidecar" reject '"s"'
  assert_shape "expect as a string is invalid" reject '{"expect":"nope"}'
  assert_shape "expect as an object is invalid" reject '{"expect":{}}'
  assert_shape "defect_exemptions as an array is invalid" reject '{"defect_exemptions":[]}'
  assert_shape "malformed JSON is invalid" reject '{not json'

  # demo_defect_verdict(): the status a stub analyzer's verdict line reduces to. A verdict that
  # passes with a warning (a drill stalled at the clip's end) is named with "[warn]" after any
  # failures, so the summaries list it, and the delta's metric set never holds it, so it cannot
  # read as a regression.
  STUB_JSON="$TREE/stub-verdicts.json"
  export STUB_JSON
  printf '#!/usr/bin/env bash\necho "Godot Engine (stub)"\ncat "$STUB_JSON"\n' > "$TREE/godot-stub"
  chmod +x "$TREE/godot-stub"
  status_of() {
    printf '{"verdicts":%s}\n' "$1" > "$STUB_JSON"
    GODOT_BIN="$TREE/godot-stub" demo_defect_verdict "$TREE" "" "$TREE" | cut -f2
  }
  assert_eq "every verdict passing reads clean" "clean" \
    "$(status_of '[{"metric":"overlap","uid":0,"pass":true}]')"
  assert_eq "a failing verdict is named" "misslotted (uid0)" \
    "$(status_of '[{"metric":"misslotted","uid":0,"pass":false}]')"
  assert_eq "a passing verdict with a warning is listed, not clean" "drill_stalled (uid0) [warn]" \
    "$(status_of '[{"metric":"overlap","uid":0,"pass":true},{"metric":"drill_stalled","uid":0,"pass":true,"warn":true}]')"
  EXCUSED='[{"metric":"blob","uid":0,"pass":true,"exempt":"why","stale_exempt":false},{"metric":"blob","uid":1,"pass":true,"exempt":"why","stale_exempt":true}]'
  assert_eq "an excused fault reads as clean unless it is asked for" "clean" "$(status_of "$EXCUSED")"
  assert_eq "asked for, it is a warning, and a stale exemption is not" "blob (uid0) [excused] [warn]" \
    "$(export DEMO_DEFECT_SHOW_EXCUSED=1; status_of "$EXCUSED")"
  assert_eq "a failure lists before a warning" "misslotted (uid1), drill_stalled (uid0) [warn]" \
    "$(status_of '[{"metric":"drill_stalled","uid":0,"pass":true,"warn":true},{"metric":"misslotted","uid":1,"pass":false}]')"
  DELTA="$SCRIPT_DIR/../../ci/website-demo-defect-delta.sh"
  for fn in metric_set warn_set quiet_verdict; do
    eval "$(sed -n "/^$fn() {/,/^}/p" "$DELTA")"
  done
  assert_eq "a warning never enters the delta's metric set" "misslotted (uid1)" \
    "$(metric_set "misslotted (uid1), drill_stalled (uid0) [warn]")"
  assert_eq "a warning the base side lacks is a new warning" "new warning: drill_stalled (uid0) [warn]" \
    "$(quiet_verdict "clean" "drill_stalled (uid0) [warn]")"
  assert_eq "a new warning beside a pre-existing failure is still named" "new warning: drill_stalled (uid0) [warn]" \
    "$(quiet_verdict "misslotted (uid1)" "misslotted (uid1), drill_stalled (uid0) [warn]")"
  assert_eq "a warning the base side has too" "warning (also on base)" \
    "$(quiet_verdict "drill_stalled (uid0) [warn]" "drill_stalled (uid0) [warn]")"
  assert_eq "failures the base side has too, no new warning" "pre-existing defects only" \
    "$(quiet_verdict "misslotted (uid1), drill_stalled (uid0) [warn]" "misslotted (uid1), drill_stalled (uid0) [warn]")"

  for fn in verdict_field short_num is_number annotate_metric; do
    eval "$(sed -n "/^$fn() {/,/^}/p" "$DELTA")"
  done
  DEMO_DEFECT_JSON_DIR="$TREE/notes"
  mkdir -p "$DEMO_DEFECT_JSON_DIR"
  printf '%s\n' '{"verdicts":[{"metric":"overlap","uid":5,"worst":7.9,"threshold":5}]}' \
    > "$DEMO_DEFECT_JSON_DIR/base--clip.json"
  printf '%s\n' '{"verdicts":[{"metric":"overlap","uid":5,"worst":4.494,"threshold":5,"worst_tick":812,"first_tick":806}]}' \
    > "$DEMO_DEFECT_JSON_DIR/pr--clip.json"
  assert_eq "a new failure says where in the clip to look" \
    "overlap (uid5: 4.494 vs 5 threshold, worst at tick 812, first past it at tick 806; merge-base 7.9)" \
    "$(annotate_metric "overlap (uid5)" base/clip pr/clip)"
  assert_eq "a verdict without ticks is quoted without them" "overlap (uid5: 7.9 vs 5 threshold; merge-base 7.9)" \
    "$(annotate_metric "overlap (uid5)" base/clip base/clip)"
  unset DEMO_DEFECT_JSON_DIR

  # The delta over a five-clip stub catalog, clips judged several at once: a clip early in the list
  # takes longest to dump, and "bad" fails on the PR side only.
  D="$TREE/delta"
  mkdir -p "$D/tools/ci" "$D/tools/lib" "$D/website/tools"
  cp "$DELTA" "$D/tools/ci/"
  cp "$SCRIPT_DIR/../demo-defect-metrics.sh" "$SCRIPT_DIR/../demo-catalog-selection.sh" \
    "$SCRIPT_DIR/../isolated-user-dir.sh" "$D/tools/lib/"
  {
    echo 'DEMOS=('
    for clip in slow bad c d e; do echo "  \"$clip|demos/inputs/$clip.json|30|100|640|input\""; done
    echo ')'
  } > "$D/website/tools/demo-catalog.sh"
  : > "$D/hash.tsv"
  for clip in slow bad c d e; do
    echo "$clip" >> "$D/changed"
    printf 'HASHCMP\t%s\tCHANGED\t40\n' "$clip" >> "$D/hash.tsv"
    for side in base pr; do
      mkdir -p "$D/tx-$side/$clip"
      : > "$D/tx-$side/$clip/state_00100.json"
    done
  done
  # shellcheck disable=SC2016 # written out for the stub to expand
  printf '%s\n' '#!/usr/bin/env bash' 'if [ "$SPARTA_DUMP_CLIPS" = "${STUB_BROKEN:-}" ]; then exit 1; fi' \
    'if [ "$SPARTA_DUMP_CLIPS" = slow ]; then sleep 1; fi' \
    'mkdir -p "$1/$SPARTA_DUMP_CLIPS"; : > "$1/$SPARTA_DUMP_CLIPS/state_00040.json"' \
    > "$D/website/tools/dump-demo-states.sh"
  # shellcheck disable=SC2016 # written out for the stub to expand
  printf '%s\n' '#!/usr/bin/env bash' 'p=true' \
    'for a in "$@"; do case "$a" in */*pr/bad) p=false;; esac; done' \
    'echo "{\"verdicts\":[{\"metric\":\"overlap\",\"uid\":0,\"pass\":$p}]}"' > "$D/godot-stub"
  chmod +x "$D/website/tools/dump-demo-states.sh" "$D/godot-stub"
  # run_delta <env assignment>...: the fragment the delta writes for the five clips.
  run_delta() {
    env DEMO_DEFECT_DENSE_BASE_TREE="$D" DEMO_DEFECT_JOBS=4 GODOT_BIN="$D/godot-stub" "$@" \
      bash "$D/tools/ci/website-demo-defect-delta.sh" "$D/tx-base" "$D/tx-pr" "$D/changed" \
      "$D/out.md" "$D" "$D/hash.tsv" > "$D/log" 2>&1 || cat "$D/log" >&2
    cat "$D/out.md"
  }
  OUT="$(run_delta DEMO_DEFECT_DENSE_MAX_CLIPS=3)"
  assert_eq "rows keep the order of the changed list, whichever clip ends first" "slow bad c d e" \
    "$(printf '%s\n' "$OUT" | sed -n 's/^| `\([a-z]*\)`.*/\1/p' | paste -sd ' ' -)"
  assert_eq "the cap goes to the first clips of the list" "slow bad c" \
    "$(printf '%s\n' "$OUT" | sed -n 's/^| `\([a-z]*\)`.*ticks apart after it.*/\1/p' | paste -sd ' ' -)"
  assert_eq "the note counts the clips past the cap" "1" \
    "$(printf '%s\n' "$OUT" | grep -c 'so 3 changed clip(s) were re-dumped.* 2 more were past the limit (3 clips' || true)"
  assert_eq "the one clip that fails on the PR side alone is counted" "1" \
    "$(printf '%s\n' "$OUT" | grep -c '^\*\*1 candidate regression clip(s)\*\*' || true)"
  assert_eq "with room for all, every clip is read closely" "5" \
    "$(run_delta | grep -c 'samples 1/2/1/3 ticks apart after it' || true)"
  assert_eq "a spent budget leaves the rest on the coarse samples" "5" \
    "$(run_delta DEMO_DEFECT_DENSE_BUDGET_SEC=0 | grep -c 'densify time budget spent' || true)"
  assert_eq "a clip whose re-dump fails is judged on the coarse samples, and says so" "c" \
    "$(run_delta STUB_BROKEN=c | sed -n 's/^| `\([a-z]*\)`.*dense re-dump failed.*/\1/p')"

  # The website sweep's report over a three-clip stub catalog: the stub analyzer answers by the
  # clip directory it is handed.
  mkdir -p "$TREE/sweep/tools/ci" "$TREE/sweep/tools/lib" "$TREE/sweep/website/tools" "$TREE/sweep/tx"
  cp "$SCRIPT_DIR/../../ci/website-demo-defect-sweep.sh" "$TREE/sweep/tools/ci/"
  cp "$SCRIPT_DIR/../demo-defect-metrics.sh" "$SCRIPT_DIR/../demo-catalog-selection.sh" \
    "$SCRIPT_DIR/../isolated-user-dir.sh" "$TREE/sweep/tools/lib/"
  printf 'DEMOS=(\n  "warnonly|demos/inputs/warnonly.json|30|100|640|input"\n  "mixed|demos/inputs/mixed.json|30|100|640|input"\n  "failonly|demos/inputs/failonly.json|30|100|640|input"\n)\n' \
    > "$TREE/sweep/website/tools/demo-catalog.sh"
  for clip in warnonly mixed failonly; do
    mkdir -p "$TREE/sweep/tx/$clip"
    : > "$TREE/sweep/tx/$clip/state_00008.json"
  done
  printf '%s\n' '#!/usr/bin/env bash' 'echo "Godot Engine (stub)"' \
    'for a in "$@"; do case "$a" in */warnonly) c=w;; */mixed) c=m;; */failonly) c=f;; esac; done' \
    'case "$c" in' \
    '  w) echo '"'"'{"verdicts":[{"metric":"overlap","uid":0,"pass":true},{"metric":"drill_stalled","uid":0,"pass":true,"warn":true}]}'"'"';;' \
    '  m) echo '"'"'{"verdicts":[{"metric":"misslotted","uid":1,"pass":false},{"metric":"drill_stalled","uid":0,"pass":true,"warn":true}]}'"'"';;' \
    '  *) echo '"'"'{"verdicts":[{"metric":"misslotted","uid":1,"pass":false}]}'"'"';;' \
    'esac' > "$TREE/sweep/godot-stub"
  chmod +x "$TREE/sweep/godot-stub"
  SUMMARY="$(SPARTA_DUMP_CLIPS="" GODOT_BIN="$TREE/sweep/godot-stub" \
    bash "$TREE/sweep/tools/ci/website-demo-defect-sweep.sh" "$TREE/sweep/tx" "$TREE/sweep/report.md" "$TREE/sweep" \
    | grep '^SWEEP-SUMMARY' | cut -f2- | tr '\t' ' ')"
  assert_eq "a warn-only clip counts clean, the other two as defects" "3 1 2 0 0 0" "$SUMMARY"
  assert_eq "the report counts the clean clip with a warning" "1" \
    "$(grep -c '^| of them with a warning | 1 |$' "$TREE/sweep/report.md" || true)"
  assert_eq "the warn-only clip is listed as a warning" "1" \
    "$(grep -c '| `warnonly` | `demos/inputs/warnonly.json` | warning: drill_stalled (uid0) \[warn\] |' "$TREE/sweep/report.md" || true)"
  assert_eq "the mixed clip is a defect naming its warning too" "1" \
    "$(grep -c '| `mixed` | `demos/inputs/mixed.json` | \*\*defect\*\*: misslotted (uid1), drill_stalled (uid0) \[warn\] |' "$TREE/sweep/report.md" || true)"
  assert_eq "the failure-only clip is a defect" "1" \
    "$(grep -c '| `failonly` | `demos/inputs/failonly.json` | \*\*defect\*\*: misslotted (uid1) |' "$TREE/sweep/report.md" || true)"
fi

if [ "$FAILURES" -gt 0 ]; then
  echo "$FAILURES assertion(s) failed" >&2
  exit 1
fi
echo "All tools/lib/demo-defect-metrics.sh assertions passed."
