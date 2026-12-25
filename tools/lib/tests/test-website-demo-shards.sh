#!/usr/bin/env bash
# Unit test for tools/ci/website-demo-shards.sh, the shard helper behind the parallel
# website demo diff (.github/workflows/website-demo-diff.yml):
#
#   clips
#     1. the shards partition the catalog: every clip in exactly one shard
#     2. each shard holds exactly the clips longest-first balancing gives it (a split
#        that put everything on shard 1 fails), and the split is deterministic
#     3. one shard holds the whole catalog; a shard past the clip count is empty
#     4. a tree with no catalog falls back to this repo's own
#     5. usage errors exit 2
#   report
#     6. every shard reporting success leaves the transcripts alone and the markdown empty
#     7. a failed shard and a shard that never reported are named, and their clips are
#        dropped from BOTH transcript trees
#     8. a setup failure and an upload failure each get their own wording
#     9. a success whose listed clip directories are missing is "transcripts-missing",
#        worded as arrived-incomplete rather than a dump failure
#    10. a PR that reweights the catalog (a clip in different shards per side) still has
#        the failed side's clips dropped from both trees
#    11. every shard is judged before any clip is dropped, so a drop never makes a
#        healthy shard look missing
#   state diff (tools/ci/website-demo-state-diff.sh)
#    12. nothing on either side reads "No clips were compared", not "identical"
#    13. a clip on one side only is still reported as new
#    14. the no-change headline says "every website demo" on a complete run and
#        "every compared clip" when DEMO_DIFF_PARTIAL is set
#   the repo's own catalog
#    15. shards cleanly at the workflow's shard count, every clip once
#   report edge cases and the workflow
#    16. a success missing a clip the shard was assigned is incomplete
#    17. an empty clip directory has its own wording; in one shard with a missing
#        directory, missing wins whichever sorts first
#    18. the workflow's cancelled() step stays silent only when a newer run of the
#        workflow (a higher run id) exists for the PR's branch
#
# No network, no Godot. Run by tools/check.sh's shell_tests check.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CI_DIR="$(cd "$SCRIPT_DIR/../../ci" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
SHARDS="$CI_DIR/website-demo-shards.sh"
FAILURES=0

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

pass() { echo "ok: $1"; }
fail() { echo "FAIL: $1"; FAILURES=$((FAILURES + 1)); }
check() {
  local label="$1" want="$2" got="$3"
  if [ "$got" = "$want" ]; then pass "$label"; else fail "$label: want '$want', got '$got'"; fi
}

# A catalog whose covered ticks are 1800, 1200, 600, 120, 120, 60 (max_frames * 60 / fps).
project="$tmp/project"
mkdir -p "$project/website/tools"
cat > "$project/website/tools/demo-catalog.sh" <<'EOF'
DEMOS=(
  "big|demos/big.json|30|900|640|replay"
  "mid|demos/mid.json|30|600|640|input"
  "small|demos/small.json|30|300|640|input"
  "tiny_a|demos/tiny_a.json|30|60|640|input"
  "tiny_b|demos/tiny_b.json|30|60|640|input"
  "dot|demos/dot.json|30|30|640|input"
)
EOF
expected="$(printf '%s\n' big dot mid small tiny_a tiny_b)"

# --- clips -------------------------------------------------------------------
all=""
for i in 1 2 3; do
  all+="$("$SHARDS" clips "$project" "$i" 3 | tr ',' '\n')"$'\n'
done
union="$(printf '%s' "$all" | grep -v '^$' | LC_ALL=C sort)"
check "shards cover every clip once" "$expected" "$union"

# Longest-first onto the lightest shard: big (1800), mid (1200) and small (600) each
# open a shard, then the 120/120/60 tail all land on the lightest, shard 3. Pinning each
# shard's exact contents (not just the union) is what fails when everything is shard 1.
check "shard 1 holds exactly the heaviest clip" "big" "$("$SHARDS" clips "$project" 1 3)"
check "shard 2 holds exactly the second heaviest" "mid" "$("$SHARDS" clips "$project" 2 3)"
check "shard 3 holds the third heaviest and the tail" "dot,small,tiny_a,tiny_b" \
  "$("$SHARDS" clips "$project" 3 3)"
check "deterministic" "$("$SHARDS" clips "$project" 2 3)" "$("$SHARDS" clips "$project" 2 3)"
check "one shard runs everything" "$(printf '%s' "$expected" | paste -sd, -)" \
  "$("$SHARDS" clips "$project" 1 1)"
check "a shard past the clip count is empty" "" "$("$SHARDS" clips "$project" 8 8)"

empty_tree="$tmp/old-tree"
mkdir -p "$empty_tree"
fallback="$("$SHARDS" clips "$empty_tree" 1 1)"
case ",$fallback," in
  *,showcase,*) pass "a tree without a catalog falls back to this repo's" ;;
  *) fail "no fallback catalog: got '$fallback'" ;;
esac

for args in "" "clips" "clips $project 0 3" "clips $project 4 3" "clips $project x 3" \
    "clips $project 1 0" "bogus" "report only"; do
  rc=0
  # shellcheck disable=SC2086
  "$SHARDS" $args >/dev/null 2>&1 || rc=$?
  check "usage error exits 2 ($args)" 2 "$rc"
done

# --- report ------------------------------------------------------------------
pr_out="$tmp/pr-transcripts"
base_out="$tmp/base-transcripts"
status="$tmp/status"
mk_transcripts() {
  rm -rf "$pr_out" "$base_out" "$status"
  mkdir -p "$status"
  local clip
  for clip in $expected; do
    mkdir -p "$pr_out/$clip" "$base_out/$clip"
    : > "$pr_out/$clip/hash_stream.jsonl"
    : > "$base_out/$clip/hash_stream.jsonl"
  done
}
report() { "$SHARDS" report "$status" 3 "$project" "$project" "$pr_out" "$base_out" "$tmp/out.md"; }

mk_transcripts
for side in pr base; do for k in 1 2 3; do echo success > "$status/$side-$k.status"; done; done
report
check "all shards ok: markdown empty" "0" "$(wc -c < "$tmp/out.md" | tr -d ' ')"
check "all shards ok: every clip kept" "6 6" \
  "$(find "$pr_out" -mindepth 1 -maxdepth 1 | wc -l | tr -d ' ') \
$(find "$base_out" -mindepth 1 -maxdepth 1 | wc -l | tr -d ' ')"

# base shard 2 failed; pr shard 3 never reported.
mk_transcripts
for side in pr base; do for k in 1 2 3; do echo success > "$status/$side-$k.status"; done; done
echo failure > "$status/base-2.status"
rm "$status/pr-3.status"
shard2="$("$SHARDS" clips "$project" 2 3 | tr ',' '\n')"
shard3="$("$SHARDS" clips "$project" 3 3 | tr ',' '\n')"
report
for clip in $shard2 $shard3; do
  if [ -e "$pr_out/$clip" ] || [ -e "$base_out/$clip" ]; then
    fail "incomplete shard's clip '$clip' still in a transcript tree"
  else
    pass "incomplete shard's clip '$clip' dropped from both trees"
  fi
done
kept="$(find "$pr_out" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ')"
want_kept=$(( 6 - $(printf '%s\n%s\n' "$shard2" "$shard3" | grep -c .) ))
check "clips of complete shards kept" "$want_kept" "$kept"
md="$(cat "$tmp/out.md")"
case "$md" in *'`base` side, shard 2 of 3: dump step ended `failure`'*) pass "failed shard named" ;;
  *) fail "failed shard not named: $md" ;; esac
case "$md" in *'`pr` side, shard 3 of 3: no result reported'*) pass "missing shard named" ;;
  *) fail "missing shard not named: $md" ;; esac
case "$md" in *'Not compared:'*) pass "skipped clips named" ;; *) fail "no clip list: $md" ;; esac

# A setup failure is worded as one, not as a dump-step failure.
mk_transcripts
for side in pr base; do for k in 1 2 3; do echo success > "$status/$side-$k.status"; done; done
echo setup-skipped > "$status/pr-2.status"
report
case "$(cat "$tmp/out.md")" in
  *'`pr` side, shard 2 of 3: setup ended `skipped` before the dump'*)
    pass "setup outcome has its own wording" ;;
  *) fail "setup wording wrong: $(cat "$tmp/out.md")" ;;
esac
case "$(cat "$tmp/out.md")" in
  *'dump step ended `setup-'*) fail "setup outcome still worded as a dump step" ;;
  *) pass "setup outcome is not called a dump step" ;;
esac

# A success whose transcripts never arrived (failed upload or download) is incomplete:
# pr shard 1 lists its clips, but one directory is gone from the pr tree.
mk_transcripts
for side in pr base; do for k in 1 2 3; do echo success > "$status/$side-$k.status"; done; done
shard1="$("$SHARDS" clips "$project" 1 3 | tr ',' '\n')"
{ echo success; printf '%s\n' $shard1; } > "$status/pr-1.status"
lost="$(printf '%s\n' $shard1 | sed -n 1p)"
rm -rf "$pr_out/$lost"
report
case "$(cat "$tmp/out.md")" in
  *'`pr` side, shard 1 of 3: the dump finished but its transcripts did not all arrive (a clip that dumped nothing arrives as missing)'*)
    pass "success with missing transcripts is incomplete" ;;
  *) fail "missing transcripts not flagged: $(cat "$tmp/out.md")" ;;
esac
case "$(cat "$tmp/out.md")" in
  *'dump step ended `transcripts-missing`'*) fail "missing transcripts called a dump failure" ;;
  *'These dump shards are incomplete'*) pass "lead-in does not claim the shards did not finish" ;;
  *) fail "lead-in wrong: $(cat "$tmp/out.md")" ;;
esac
if [ -e "$base_out/$lost" ]; then fail "missing-transcript clip kept on the base side"
else pass "missing-transcript clips dropped from both trees"; fi

# An upload failure is worded as one, not as a dump-step failure.
mk_transcripts
for side in pr base; do for k in 1 2 3; do echo success > "$status/$side-$k.status"; done; done
echo upload-failure > "$status/base-3.status"
report
case "$(cat "$tmp/out.md")" in
  *'`base` side, shard 3 of 3: the transcript upload ended `failure`'*)
    pass "upload outcome has its own wording" ;;
  *) fail "upload wording wrong: $(cat "$tmp/out.md")" ;;
esac

# A success that lists fewer clips than the shard was assigned is incomplete: the status
# names only the directories the dump produced, so the assignment is what exposes a
# clip the dump never reached.
mk_transcripts
for side in pr base; do for k in 1 2 3; do echo success > "$status/$side-$k.status"; done; done
shard3_clips="$("$SHARDS" clips "$project" 3 3 | tr ',' '\n')"
short="$(printf '%s\n' $shard3_clips | sed -n 1p)"
rm -rf "$pr_out/$short"
{ echo success; printf '%s\n' $shard3_clips | grep -vx "$short"; } > "$status/pr-3.status"
report
case "$(cat "$tmp/out.md")" in
  *'`pr` side, shard 3 of 3: the dump finished but its transcripts did not all arrive (a clip that dumped nothing arrives as missing)'*)
    pass "success missing an assigned clip is incomplete" ;;
  *) fail "assigned clip missing not flagged: $(cat "$tmp/out.md")" ;;
esac
dropped_ok=1
for clip in $shard3_clips; do
  { [ ! -e "$pr_out/$clip" ] && [ ! -e "$base_out/$clip" ]; } || dropped_ok=0
done
check "assigned-clip gap: the shard's clips leave both trees" 1 "$dropped_ok"

# An empty clip directory is its own case, not "transcripts-missing".
mk_transcripts
for side in pr base; do for k in 1 2 3; do echo success > "$status/$side-$k.status"; done; done
rm -rf "${base_out:?}/big"
mkdir "$base_out/big"
report
case "$(cat "$tmp/out.md")" in
  *'`base` side, shard 1 of 3: the dump finished but a clip directory arrived empty'*)
    pass "an empty clip directory has its own wording" ;;
  *) fail "empty clip directory not flagged: $(cat "$tmp/out.md")" ;;
esac
case "$(cat "$tmp/out.md")" in
  *'did not all arrive'*) fail "empty directory worded as missing transcripts" ;;
  *) pass "an empty clip directory is not called missing" ;;
esac

# An empty directory that sorts before a missing one in the same shard must not mask it:
# shard 3 holds dot, small, tiny_a, tiny_b; dot is empty and tiny_b is gone.
mk_transcripts
for side in pr base; do for k in 1 2 3; do echo success > "$status/$side-$k.status"; done; done
rm -rf "${pr_out:?}/dot" "${pr_out:?}/tiny_b"
mkdir "$pr_out/dot"
report
case "$(cat "$tmp/out.md")" in
  *'`pr` side, shard 3 of 3: the dump finished but its transcripts did not all arrive (a clip that dumped nothing arrives as missing)'*)
    pass "a missing directory outranks an earlier-sorting empty one" ;;
  *) fail "empty masked a missing directory: $(cat "$tmp/out.md")" ;;
esac
dropped_ok=1
for clip in dot small tiny_a tiny_b; do
  { [ ! -e "$pr_out/$clip" ] && [ ! -e "$base_out/$clip" ]; } || dropped_ok=0
done
check "empty-plus-missing shard: its clips leave both trees" 1 "$dropped_ok"

# The workflow posts a note when the diff job is cancelled (its timeout or a re-run), unless
# a newer run of the workflow exists for the PR's branch (a higher run id).
workflow="$REPO_ROOT/.github/workflows/website-demo-diff.yml"
cancelled_step="$(awk '
  /^[^ ]|^  [^ ]/ { p = 0 }
  /^      - / { p = ($0 ~ /^      - name: Post failure comment after a timeout/) }
  p' "$workflow")"
case "$cancelled_step" in
  *'if: cancelled()'*'gh run list -R "$REPO" --workflow website-demo-diff.yml --branch "$HEAD_REF"'*'if [ "$id" -gt "$GITHUB_RUN_ID" ]; then'*'exit 0'*)
    pass "cancelled() step stays silent when a newer run of the workflow exists" ;;
  *) fail "no cancelled() step comparing run ids: $cancelled_step" ;;
esac

# A PR that reweights the catalog puts a clip in different shards on the two sides; the
# failure of either side's shard must still drop that clip from both trees.
base_project="$tmp/base-project"
mkdir -p "$base_project/website/tools"
sed 's/"tiny_a|demos\/tiny_a.json|30|60/"tiny_a|demos\/tiny_a.json|30|3000/' \
  "$project/website/tools/demo-catalog.sh" > "$base_project/website/tools/demo-catalog.sh"
mk_transcripts
for side in pr base; do for k in 1 2 3; do echo success > "$status/$side-$k.status"; done; done
echo failure > "$status/base-1.status"
base_shard1="$("$SHARDS" clips "$base_project" 1 3 | tr ',' '\n')"
"$SHARDS" report "$status" 3 "$project" "$base_project" "$pr_out" "$base_out" "$tmp/out.md"
dropped_ok=1
for clip in $base_shard1; do
  { [ ! -e "$pr_out/$clip" ] && [ ! -e "$base_out/$clip" ]; } || dropped_ok=0
done
check "differing catalogs: the failed side's clips leave both trees" 1 "$dropped_ok"

# Judging happens before dropping: pr shard 1 fails and its clips are dropped from the
# base tree too, but a healthy base shard listing one of them stays a success.
mk_transcripts
for side in pr base; do for k in 1 2 3; do echo success > "$status/$side-$k.status"; done; done
echo failure > "$status/pr-1.status"
for k in 1 2 3; do
  { echo success; "$SHARDS" clips "$base_project" "$k" 3 | tr ',' '\n'; } > "$status/base-$k.status"
done
"$SHARDS" report "$status" 3 "$project" "$base_project" "$pr_out" "$base_out" "$tmp/out.md"
case "$(cat "$tmp/out.md")" in
  *'`base` side'*) fail "a drop made a healthy shard look missing: $(cat "$tmp/out.md")" ;;
  *'`pr` side, shard 1 of 3'*) pass "healthy shards are judged before any clip is dropped" ;;
  *) fail "failed pr shard 1 not named: $(cat "$tmp/out.md")" ;;
esac

# --- state diff headline when every share failed --------------------------------
if command -v jq >/dev/null 2>&1; then
  DIFF="$CI_DIR/website-demo-state-diff.sh"
  mkdir -p "$tmp/none-pr" "$tmp/none-base"
  "$DIFF" "$tmp/none-base" "$tmp/none-pr" "$tmp/none.md" >/dev/null
  case "$(cat "$tmp/none.md")" in
    *'No clips were compared'*) pass "nothing compared: says so" ;;
    *) fail "nothing compared: wrong headline: $(cat "$tmp/none.md")" ;;
  esac
  case "$(cat "$tmp/none.md")" in
    *identically*) fail "nothing compared: still claims identical plays" ;;
    *) pass "nothing compared: no false all-clear" ;;
  esac
  # The no-change headline says "every website demo" only when no shard is missing.
  mkdir -p "$tmp/same-pr/c1" "$tmp/same-base/c1"
  printf 'HASHCMP\tc1\tSAME\t\t\n' > "$tmp/same.tsv"
  "$DIFF" "$tmp/same-base" "$tmp/same-pr" "$tmp/same.md" "$tmp/same.tsv" >/dev/null
  case "$(cat "$tmp/same.md")" in
    *'of every website demo plays out'*) pass "complete run: headline says every website demo" ;;
    *) fail "complete-run headline: $(cat "$tmp/same.md")" ;;
  esac
  DEMO_DIFF_PARTIAL=1 "$DIFF" "$tmp/same-base" "$tmp/same-pr" "$tmp/same-p.md" \
    "$tmp/same.tsv" >/dev/null
  case "$(cat "$tmp/same-p.md")" in
    *'of every compared clip plays out'*) pass "partial run: headline says every compared clip" ;;
    *) fail "partial-run headline: $(cat "$tmp/same-p.md")" ;;
  esac
  mkdir -p "$tmp/one-pr/solo"
  "$DIFF" "$tmp/none-base" "$tmp/one-pr" "$tmp/one.md" >/dev/null
  case "$(cat "$tmp/one.md")" in
    *'No clips were compared'*) fail "a new clip alone is not 'nothing compared'" ;;
    *'New clips'*) pass "a clip on one side is still reported as new" ;;
    *) fail "new clip not reported: $(cat "$tmp/one.md")" ;;
  esac
else
  echo "skip: jq not found; state diff headline cases not run"
fi

# --- the repo's own catalog ----------------------------------------------------
workflow_count="$(sed -n 's/^  DEMO_DIFF_SHARD_COUNT: \([0-9][0-9]*\).*/\1/p' \
  "$REPO_ROOT/.github/workflows/website-demo-diff.yml")"
check "workflow declares a shard count" 1 \
  "$(printf '%s\n' "$workflow_count" | grep -c '^[0-9][0-9]*$')"
repo_all="$(for i in $(seq 1 "$workflow_count"); do
    "$SHARDS" clips "$REPO_ROOT" "$i" "$workflow_count" | tr ',' '\n'
  done | grep -v '^$' | LC_ALL=C sort)"
repo_want="$(bash -c ". '$REPO_ROOT/website/tools/demo-catalog.sh'; \
  for s in \"\${DEMOS[@]}\"; do echo \"\${s%%|*}\"; done" | LC_ALL=C sort)"
check "repo catalog: $workflow_count shards cover every clip once" "$repo_want" "$repo_all"

if [ "$FAILURES" -ne 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all passed"
