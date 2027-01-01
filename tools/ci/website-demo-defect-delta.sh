#!/usr/bin/env bash
# Per-changed-clip defect delta: run the deterministic DemoDefects analyzer
# (tools/demo/analyze_transcript.gd) over BOTH sides' FULL transcripts of every clip the
# state diff flagged as changed, and emit a markdown fragment labeling any defect that
# fires on the PR side but not the merge-base as a CANDIDATE REGRESSION. This is the
# algorithmic core of the demo-diff classification: most changed clips are the PR's own
# intended effect, and a clean both-sides defect scan says so mechanically -- reviewer
# judgment narrows to the delta rows.
#
# EVERY DELTA IS POST-DIVERGENCE, STRUCTURALLY. The hash pre-filter's first divergent tick
# is the first tick at which the two runs' per-tick state hash differs, and that hash
# (DemoStateHash.cheap_tick_hash, written EVERY tick) covers each unit's position plus the
# whole `_sim_soldier_pos` byte array -- exactly the data the position-derived metrics are
# computed from. So below that tick the two sides are bit-identical by construction and no
# metric can differ; any difference this script reports necessarily developed after it.
#
# That is why the scan is NOT bounded to the pre-divergence ticks: bounding there would not
# narrow the comparison, it would empty it, and every row would report a vacuous machine
# clear. What the divergence tick is good for is CALIBRATION, so it is reported instead:
# a clip that diverges at tick 960 of 1300 had a short chaotic tail to grow a difference in,
# while one that diverges at tick 60 was restructured wholesale and its delta is far more
# likely to mean something. A reviewer needs that number to tell those two rows apart --
# without it, both just read "candidate regression".
#
# Usage: website-demo-defect-delta.sh <baseline-dir> <pr-dir> <changed-list> <out-fragment> \
#            [pr-tree] [hash-verdict]
#
#   baseline-dir / pr-dir  The two transcript trees the state diff compared.
#   changed-list           One clip name per line (the diff script's .changed output).
#   out-fragment           Markdown fragment to write (empty file when nothing to report).
#   pr-tree                Project root whose analyzer runs (default: cwd). Always the PR
#                          side's tree, so both sides are judged by the same metrics.
#   hash-verdict           Optional HASHCMP lines (analyze_transcript.gd
#                          --compare-hash-trees). Supplies each clip's first divergent tick
#                          for the calibration column; without it that column reads
#                          "unknown" and nothing else changes.
#
# Environment:
#   DEMO_DEFECT_JSON_DIR   Where each side's raw analyzer JSON is kept (see
#                          tools/lib/demo-defect-metrics.sh). Unset, the script uses a
#                          temp dir it removes on exit; the workflow points it at a path
#                          it then uploads as a run artifact, so a PR author can quote
#                          CI's own numbers in a defect_exemptions reason instead of
#                          re-dumping locally.
#   GITHUB_RUN_ID          When set (GitHub Actions), the fragment ends with a pointer to
#                          the run artifact carrying the transcripts and analyzer JSON.
#   DEMO_DEFECT_DENSE_BASE_TREE
#                          Merge-base checkout. When set, each changed clip with a known
#                          divergence tick is re-dumped on both trees with extra samples
#                          from that tick to the clip's end, and judged on those (see
#                          densify_clip below). Unset, every row uses the regular samples.
#   DEMO_DEFECT_DENSE_STEP Gaps in ticks between samples inside that window: one number, or
#                          a comma list gone through again and again (default 1,2,1,3;
#                          SPARTA_STATE_DENSE_STEP in dump-demo-states.sh says why).
#   DEMO_DEFECT_DENSE_MAX_CLIPS
#                          Most clips densified per run (default 60).
#   DEMO_DEFECT_DENSE_BUDGET_SEC
#                          Wall-clock seconds the dense re-dumps may use in total (default
#                          900). A re-dump simulates the whole clip on both trees, and clip
#                          lengths vary about 40x across the catalog, so the clip cap alone
#                          does not bound the cost. Once either limit is hit, the remaining
#                          rows use the regular samples and say so.
#   DEMO_DEFECT_JOBS       Clips judged at once, dense re-dumps included (default: one a core).
#
# A side whose transcripts lack the FULL-dump fields (a merge-base predating them)
# reports "n/a" rather than failing -- absence of data is not a defect, and the
# comparison self-resolves once both sides carry the schema. A defect never fails the
# run: like the state diff itself, this is informational; the PR's OWN demo has its real
# gate in demo-video.yml. Exit code is 1 only when a clip could not be judged at all.
set -euo pipefail

BASELINE_DIR="${1:?usage: website-demo-defect-delta.sh <baseline-dir> <pr-dir> <changed-list> <out-fragment> [pr-tree] [hash-verdict]}"
PR_DIR="${2:?usage: website-demo-defect-delta.sh <baseline-dir> <pr-dir> <changed-list> <out-fragment> [pr-tree] [hash-verdict]}"
CHANGED_LIST="${3:?usage: website-demo-defect-delta.sh <baseline-dir> <pr-dir> <changed-list> <out-fragment> [pr-tree] [hash-verdict]}"
OUT_MD="${4:?usage: website-demo-defect-delta.sh <baseline-dir> <pr-dir> <changed-list> <out-fragment> [pr-tree] [hash-verdict]}"
PR_TREE="${5:-$PWD}"
HASH_VERDICT="${6:-}"
GODOT_BIN="${GODOT_BIN:-godot}"

command -v jq >/dev/null 2>&1 || { echo "error: jq not found on PATH" >&2; exit 1; }

: > "$OUT_MD"
if [ ! -s "$CHANGED_LIST" ]; then
  echo "No changed clips; no defect delta to compute."
  exit 0
fi

# A caller that wants the analyzer JSON kept (the workflow uploads it) sets the dir; left
# unset, it is a temp dir this script owns and removes on exit, created only once there is
# work to do.
if [ -z "${DEMO_DEFECT_JSON_DIR:-}" ]; then
  DEMO_DEFECT_JSON_DIR="$(mktemp -d)"
  DEMO_DEFECT_JSON_DIR_OWNED=1
  trap 'rm -rf "$DEMO_DEFECT_JSON_DIR"' EXIT
fi
export DEMO_DEFECT_JSON_DIR

# The catalog maps clip names to their source scripts, whose declared `expect` assertions
# and `defect_exemptions` join the scan on both sides -- an input row's own script, or a
# replay row's <name>.defects.json sidecar when one exists (see demos/README.md's
# "Sidecar declarations" section).
# shellcheck source=../../website/tools/demo-catalog.sh
. "$PR_TREE/website/tools/demo-catalog.sh"

# Both helpers below are shared with the absolute catalog sweep
# (tools/ci/website-demo-defect-sweep.sh), which needs the identical reduction --
# see the lib's own header for why a second copy here would drift silently.
# shellcheck source=../lib/demo-defect-metrics.sh
. "$PR_TREE/tools/lib/demo-defect-metrics.sh"

# Failing metrics for one transcript dir, as "metric (uidN), ..." | "clean" | "n/a".
# The delta deliberately ignores the analyzer's rc (field 1 of the shared verdict): a
# clip whose own declarations are malformed reduces to "n/a" here, which this script
# already reports as an unjudgeable side rather than a clean one.
failing_metrics() {
  demo_defect_verdict "$1" "$2" "$PR_TREE" | cut -f2
}

# The first divergent tick the hash pre-filter recorded for a clip, or empty when it
# reported anything other than CHANGED (or no verdict file was passed at all).
divergence_tick() {
  [ -n "$HASH_VERDICT" ] && [ -f "$HASH_VERDICT" ] || return 0
  awk -F'\t' -v n="$1" '$1=="HASHCMP" && $2==n && $3=="CHANGED" {print $4; exit}' "$HASH_VERDICT"
}

# The highest tick a transcript dir holds a snapshot for, read from the state_<tick>.json
# filenames alone -- no Godot run, no JSON parse. Empty when the dir holds none.
last_snapshot_tick() {
  ls "$1"/state_*.json 2>/dev/null \
    | sed 's|.*/state_||; s|\.json$||' | grep -E '^[0-9]+$' | sort -n | tail -1
}

# "tick 960 of 1300 (26% downstream)" -- when the divergence landed, and how much of the
# clip sits after it, which is the range any reported difference had to develop over.
#
# Both ticks are normalized through 10# before any arithmetic. The snapshot tick comes out
# of a state_%05d.json filename, so it is ALWAYS zero-padded, and bash reads a leading-zero
# numeral as OCTAL: "00960" aborts the script outright under `set -e` ("value too great for
# base", since 9 is not an octal digit), and a value whose digits happen to all be octal-
# valid computes silently wrong instead. The HASHCMP tick is unpadded today, but it is
# normalized too so a future format change cannot reintroduce this.
divergence_label() {
  local div="$1" last="$2" downstream
  if [ -z "$div" ]; then
    printf 'unknown'
    return 0
  fi
  div=$(( 10#$div ))
  if [ -n "$last" ]; then
    last=$(( 10#$last ))
  else
    last=0
  fi
  if [ "$last" -le 0 ]; then
    printf 'tick %d' "$div"
    return 0
  fi
  # A divergence past the last SAMPLED tick is possible -- the hash stream is written every
  # tick while snapshots are sparse -- and means no sampled tick is downstream of it.
  downstream=$(( (last - div) * 100 / last ))
  if [ "$downstream" -lt 0 ]; then
    downstream=0
  fi
  printf 'tick %d of %d (%d%% downstream)' "$div" "$last" "$downstream"
}

# The metrics failing on the PR side ($2) that are absent from the merge-base side ($1).
# "clean" and "n/a" are statuses, not metrics, so they never enter a difference; nor does a
# "[warn]" entry, a status the analyzer reports without failing the clip, which still shows
# in the row's two failing-metric columns.
metric_set() {
  printf '%s\n' "$1" | tr ',' '\n' | sed 's/^ *//; s/ *$//' \
    | grep -vxE 'clean|n/a|' | grep -v '\[warn\]$' | sort -u || true
}

new_metrics() {
  comm -13 <(metric_set "$1") <(metric_set "$2") || true
}

# The "[warn]" entries of a status: verdicts the analyzer reports without failing the clip.
warn_set() {
  printf '%s\n' "$1" | tr ',' '\n' | sed 's/^ *//; s/ *$//' | grep '\[warn\]$' | sort -u || true
}

# The verdict of a row whose PR side ($2) adds no failing metric to the merge-base side ($1):
# "new warning: <entries>" when the PR side warns where the base side does not, "warning (also
# on base)" when its every warning is on the base side too and it fails nothing, and "pre-existing
# defects only" when it fails only what the base side fails. A warning never fails the clip, so
# none of these counts as a candidate regression.
quiet_verdict() {
  local new_warns
  new_warns="$(comm -13 <(warn_set "$1") <(warn_set "$2") || true)"
  if [ -n "$new_warns" ]; then
    printf 'new warning: %s' "$(printf '%s\n' "$new_warns" | paste -sd ',' - | sed 's/,/, /g')"
  elif [ -n "$(warn_set "$2")" ] && [ -z "$(metric_set "$2")" ]; then
    printf 'warning (also on base)'
  else
    printf 'pre-existing defects only'
  fi
}

# One verdict field (worst or threshold) for a metric/uid pair, read from the JSON the
# shared helper kept for that transcript dir; empty when the file or verdict is missing.
verdict_field() {
  local dir="$1" metric="$2" uid="$3" field="$4" f
  f="$DEMO_DEFECT_JSON_DIR/$(basename "$(dirname "$dir")")--$(basename "$dir").json"
  [ -f "$f" ] || return 0
  jq -r --arg m "$metric" --argjson u "$uid" --arg k "$field" \
    '[.verdicts[] | select(.metric == $m and .uid == $u)] | first | .[$k] // empty' "$f" \
    2>/dev/null || true
}

# Trim an analyzer float for the table: 4 significant digits is enough to quote in an
# exemption reason and short enough to keep the row readable.
short_num() {
  printf '%s' "$1" | awk '{ if ($1 == int($1)) printf "%d", $1; else printf "%.4g", $1 }'
}

# True when the argument is a plain decimal number (optionally signed, with a fraction or
# an exponent). An `expect:` verdict's worst/threshold can be a string or a boolean, and awk
# would silently coerce either to 0, so the annotation below is reserved for real numbers.
is_number() {
  case "$1" in
    ''|*[!0-9.eE+-]*) return 1 ;;
  esac
  printf '%s' "$1" | grep -Eq '^[+-]?([0-9]+([.][0-9]*)?|[.][0-9]+)([eE][+-]?[0-9]+)?$'
}

# "overlap (uid8: 4.494 vs 5 threshold, worst at tick 812, first past it at tick 806; merge-base
# 7.928)" for one new PR-side metric, so the row carries the numbers an exemption reason has to
# quote and says where in the clip to look. Falls back to the bare
# "metric (uidN)" when the JSON is unavailable, for an `expect:` assertion (whose values
# are the scripted field's own, not a physics measurement), or when either value is not
# a number.
annotate_metric() {
  local entry="$1" base_dir="$2" pr_dir="$3" metric uid worst thr base_worst out at
  # The entry is the helper's own "metric (uidN)" shape; anything else is left as is.
  if [[ ! "$entry" =~ ^([^[:space:]]+)\ \(uid([0-9]+)\)$ ]]; then
    printf '%s' "$entry"
    return 0
  fi
  metric="${BASH_REMATCH[1]}"
  uid="${BASH_REMATCH[2]}"
  case "$metric" in expect:*) printf '%s' "$entry"; return 0 ;; esac
  worst="$(verdict_field "$pr_dir" "$metric" "$uid" worst)"
  thr="$(verdict_field "$pr_dir" "$metric" "$uid" threshold)"
  if ! is_number "$worst" || ! is_number "$thr"; then
    printf '%s' "$entry"
    return 0
  fi
  out="$metric (uid$uid: $(short_num "$worst") vs $(short_num "$thr") threshold"
  at="$(verdict_field "$pr_dir" "$metric" "$uid" worst_tick)"
  if is_number "$at"; then
    out="$out, worst at tick $(short_num "$at")"
  fi
  at="$(verdict_field "$pr_dir" "$metric" "$uid" first_tick)"
  if is_number "$at"; then
    out="$out, first past it at tick $(short_num "$at")"
  fi
  base_worst="$(verdict_field "$base_dir" "$metric" "$uid" worst)"
  if is_number "$base_worst"; then
    out="$out; merge-base $(short_num "$base_worst")"
  fi
  printf '%s)' "$out"
}

# Dense re-dump of each changed clip's divergent window. The regular transcripts sample
# every 60 ticks, and DemoDefects' facing metrics compare consecutive SAMPLES, so a facing
# snap that starts and ends between two samples is invisible to them. When
# DEMO_DEFECT_DENSE_BASE_TREE names the merge-base checkout, a changed clip with a known
# divergence tick is re-dumped on both trees with extra samples
# DEMO_DEFECT_DENSE_STEP ticks apart from that tick to the clip's end, and its row is judged on
# those dumps instead. Only the window is dense and only changed clips are re-dumped, but
# a full dump at that density runs to ~100 MB for an 800-tick clip, so each clip's dense
# dumps are deleted once its row is built. Densifying stops at DEMO_DEFECT_DENSE_MAX_CLIPS
# clips or DEMO_DEFECT_DENSE_BUDGET_SEC seconds, whichever comes first; rows past either
# limit stay on the regular samples and say so.
DENSE_BASE_TREE="${DEMO_DEFECT_DENSE_BASE_TREE:-}"
# A fault that the clip's script excuses is listed as a warning, so a row says when a PR adds one.
export DEMO_DEFECT_SHOW_EXCUSED=1
DENSE_STEP="${DEMO_DEFECT_DENSE_STEP:-1,2,1,3}"
DENSE_MAX="${DEMO_DEFECT_DENSE_MAX_CLIPS:-60}"
DENSE_BUDGET="${DEMO_DEFECT_DENSE_BUDGET_SEC:-900}"
JOBS="${DEMO_DEFECT_JOBS:-$(nproc 2>/dev/null || echo 1)}"
DENSE_START=$SECONDS
# Each clip's row, and what became of its dense re-dump, in files numbered in the order of the
# changed list: clips are judged several at once and end in any order.
WORK_ROOT="$(mktemp -d)"
trap 'rm -rf "$WORK_ROOT"; [ -z "${DEMO_DEFECT_JSON_DIR_OWNED:-}" ] || rm -rf "$DEMO_DEFECT_JSON_DIR"' EXIT

# densify_clip <name> <divergence-tick> <dir> -- dense-dump <name> on both trees into
# <dir>/dense-base and <dir>/dense-pr. The PR tree's dumper runs against both
# checkouts, as the regular dump step does. On failure the dumper's log is printed and
# the caller falls back to the regular samples.
densify_clip() {
  local name="$1" div="$2" dir="$3" side tree log
  for side in base pr; do
    if [ "$side" = base ]; then tree="$DENSE_BASE_TREE"; else tree="$PR_TREE"; fi
    log="$dir/$side.log"
    if ! SPARTA_DUMP_CLIPS="$name" SPARTA_STATE_DENSE_FROM="$div" SPARTA_STATE_DENSE_STEP="$DENSE_STEP" \
        GODOT_BIN="$GODOT_BIN" "$PR_TREE/website/tools/dump-demo-states.sh" \
        "$dir/dense-$side" "$tree" > "$log" 2>&1; then
      echo "::warning::dense re-dump of '$name' ($side) failed; judging it on the regular samples. Dumper log:" >&2
      cat "$log" >&2
      return 1
    fi
  done
}

# judge_clip <n> <name> <may-densify: 1|0> -- judge one changed clip on both sides and write its
# table row to $WORK_ROOT/<n>.row, "dense" or "skipped" to <n>.dense when its samples were in
# question, and <n>.regression when it is a candidate regression.
judge_clip() {
  local n="$1" name="$2" may="$3" script_src base_dir pr_dir div sampling dir
  local base_fail pr_fail div_label verdict new_in_pr annotated entry
  script_src="$(demo_clip_script_source "$name" "$PR_TREE")"
  base_dir="$BASELINE_DIR/$name"
  pr_dir="$PR_DIR/$name"
  div="$(divergence_tick "$name")"
  sampling=""
  dir="$WORK_ROOT/dense-$n"
  if [ -n "$DENSE_BASE_TREE" ] && [ -n "$div" ]; then
    if [ "$may" -eq 0 ]; then
      echo skipped > "$WORK_ROOT/$n.dense"
      sampling="; 60-tick samples (densify clip cap reached)"
    elif [ $((SECONDS - DENSE_START)) -ge "$DENSE_BUDGET" ]; then
      echo skipped > "$WORK_ROOT/$n.dense"
      sampling="; 60-tick samples (densify time budget spent)"
    elif mkdir -p "$dir" && densify_clip "$name" "$div" "$dir"; then
      base_dir="$dir/dense-base/$name"
      pr_dir="$dir/dense-pr/$name"
      echo dense > "$WORK_ROOT/$n.dense"
      sampling="; samples ${DENSE_STEP//,/\/} ticks apart after it"
    else
      sampling="; 60-tick samples (dense re-dump failed)"
    fi
  fi
  base_fail="$(failing_metrics "$base_dir" "$script_src")"
  pr_fail="$(failing_metrics "$pr_dir" "$script_src")"
  div_label="$(divergence_label "$div" "$(last_snapshot_tick "$PR_DIR/$name")")$sampling"

  verdict="no new defects"
  if [ "$pr_fail" = "n/a" ] || [ "$base_fail" = "n/a" ]; then
    verdict="n/a (a side lacks full-dump data)"
  elif [ "$pr_fail" != "clean" ]; then
    new_in_pr="$(new_metrics "$base_fail" "$pr_fail")"
    if [ -n "$new_in_pr" ]; then
      annotated=""
      while IFS= read -r entry; do
        [ -n "$entry" ] || continue
        annotated="$annotated$(annotate_metric "$entry" "$base_dir" "$pr_dir"), "
      done <<<"$new_in_pr"
      verdict="**candidate regression**: ${annotated%, }"
      : > "$WORK_ROOT/$n.regression"
    else
      verdict="$(quiet_verdict "$base_fail" "$pr_fail")"
    fi
  fi
  printf '| `%s` | %s | %s | %s | %s |\n' "$name" "$div_label" "$base_fail" "$pr_fail" "$verdict" \
    > "$WORK_ROOT/$n.row"
  # Dense dumps are only needed for this row; free the disk before the next clip.
  rm -rf "$dir"
}

# The clip cap goes to the first clips of the list, whatever order they end in.
N=0
MAY_DENSIFY=0
while IFS= read -r name; do
  [ -n "$name" ] || continue
  [ -d "$BASELINE_DIR/$name" ] && [ -d "$PR_DIR/$name" ] || continue
  may=0
  if [ -n "$(divergence_tick "$name")" ] && [ "$MAY_DENSIFY" -lt "$DENSE_MAX" ]; then
    may=1
    MAY_DENSIFY=$((MAY_DENSIFY + 1))
  fi
  while [ "$(jobs -rp | wc -l)" -ge "$JOBS" ]; do
    wait -n || true   # a clip that failed leaves no row, which is caught below
  done
  judge_clip "$(printf '%04d' "$N")" "$name" "$may" < /dev/null &
  N=$((N + 1))
done < "$CHANGED_LIST"
wait

ROWS="$(cat "$WORK_ROOT"/*.row 2>/dev/null || true)"
count_of() {
  find "$WORK_ROOT" -maxdepth 1 -name "$1" | wc -l | tr -d ' '
}
REGRESSION_COUNT="$(count_of '*.regression')"
if [ "$(count_of '*.row')" -ne "$N" ]; then
  echo "error: $((N - $(count_of '*.row'))) of $N changed clips could not be judged; see the output above" >&2
  exit 1
fi
DENSE_COUNT="$({ cat "$WORK_ROOT"/*.dense 2>/dev/null || true; } | grep -c '^dense$' || true)"
DENSE_SKIPPED="$({ cat "$WORK_ROOT"/*.dense 2>/dev/null || true; } | grep -c '^skipped$' || true)"

if [ -z "$ROWS" ]; then
  echo "Changed clips had no comparable transcript pairs; no defect delta."
  exit 0
fi

{
  printf '\n**Defect delta** (deterministic DemoDefects verdicts on each side, judged by this PR'\''s own analyzer -- a defect firing only on the PR side is a candidate regression; everything else is machine-cleared).\n\n'
  printf 'The **Diverges** column calibrates each row. Both runs are bit-identical up to the divergence tick, so every difference below necessarily developed after it -- the question is how much room it had to develop in. A row that diverges late, with only a few percent of the clip downstream, is reporting a short chaotic tail and is weak evidence about the change; one that diverges early was restructured wholesale, and its delta is far more likely to be real.\n\n'
  printf '| Demo | Diverges | Merge-base failing | PR failing | Delta |\n|---|---|---|---|---|\n%s\n' "$ROWS"
  if [ "$REGRESSION_COUNT" -gt 0 ]; then
    printf '\n**%d candidate regression clip(s)** -- review those rows first, weighting each by its Diverges column.\n' "$REGRESSION_COUNT"
  fi
  if [ -n "$DENSE_BASE_TREE" ]; then
    printf '\nThe Diverges column also says how each row was sampled. The transcripts above sample every 60 ticks, which can step over a facing snap that starts and ends between two samples, so %d changed clip(s) were re-dumped on both sides with samples %s ticks apart from the divergence to the clip end and judged on that.' "$DENSE_COUNT" "${DENSE_STEP//,/\/}"
    if [ "$DENSE_SKIPPED" -gt 0 ]; then
      printf ' %d more were past the limit (%d clips or %d s of re-dumping) and use the 60-tick samples.' "$DENSE_SKIPPED" "$DENSE_MAX" "$DENSE_BUDGET"
    fi
    printf '\n'
  fi
  if [ -n "${GITHUB_RUN_ID:-}" ]; then
    printf '\n<sub>A candidate row quotes the PR side'\''s worst value against the metric'\''s threshold (a floor for overlap and blob, a ceiling for follow error, misslotted and the rest, in the analyzer'\''s own direction per metric), then the ticks at which it was worst and first went past the threshold, then the merge-base'\''s value, so an exemption reason can cite CI'\''s own numbers. The changed clips'\'' transcripts on both sides and every analyzer JSON are attached to this run as the artifact `website-demo-diff-%s`.</sub>\n' "$GITHUB_RUN_ID"
  fi
} >> "$OUT_MD"

echo "Wrote $OUT_MD ($REGRESSION_COUNT candidate regressions)"
