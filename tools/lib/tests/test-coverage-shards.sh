#!/usr/bin/env bash
# Unit test for the sharded coverage run's helpers in tools/ci/:
#
#   coverage-shards.sh
#     1. the shards partition every test_*.gd under test/ (subdirectories too):
#        each script in exactly one shard, other files in none
#     2. heavy scripts land on different shards, and the split is deterministic
#     3. an unlisted script still lands in a shard, at the default weight
#     4. usage errors and a missing weights file exit 2
#   merge-lcov.sh
#     5. hit counts sum per line; a line one report lacks is kept; LF/LH recomputed
#     6. a malformed or empty report fails
#   coverage-shard-weights.sh
#     7. durations come from the stamps between script lines, the largest across
#        logs wins, and the last script runs to the log's last stamp
#   the repo's own weights file
#     8. lists only scripts that exist (a stale entry means the file needs
#        regenerating)
#
# No network, no Godot. Run by tools/check.sh's shell_tests check.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CI_DIR="$(cd "$SCRIPT_DIR/../../ci" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
SHARDS="$CI_DIR/coverage-shards.sh"
MERGE="$CI_DIR/merge-lcov.sh"
WEIGHTS="$CI_DIR/coverage-shard-weights.sh"
FAILURES=0

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

pass() { echo "ok: $1"; }
fail() { echo "FAIL: $1"; FAILURES=$((FAILURES + 1)); }
check() {
  local label="$1" want="$2" got="$3"
  if [ "$got" = "$want" ]; then pass "$label"; else fail "$label: want '$want', got '$got'"; fi
}

# --- coverage-shards.sh ------------------------------------------------------
project="$tmp/project"
mkdir -p "$project/test/unit" "$project/test/sub/deeper" "$project/test/helpers"
for name in a b c d e f g; do : > "$project/test/unit/test_$name.gd"; done
: > "$project/test/sub/deeper/test_nested.gd"
: > "$project/test/helpers/helper.gd"
: > "$project/test/unit/test_a.gd.uid"
printf 'res://test/unit/test_a.gd\t1000\nres://test/unit/test_b.gd\t900\nres://test/unit/test_c.gd\t800\nres://test/unit/test_d.gd\t5\nres://test/unit/test_e.gd\t5\nres://test/unit/test_f.gd\t5\nres://test/sub/deeper/test_nested.gd\t5\n' > "$tmp/weights.tsv"

run_shard() {
  COVERAGE_SHARD_TEST_ROOT="$project" COVERAGE_SHARD_WEIGHTS="$tmp/weights.tsv" \
    "$SHARDS" "$@" 2>/dev/null
}

all=""
for i in 1 2 3; do
  all+="$(run_shard "$i" 3)"$'\n'
done
union="$(printf '%s' "$all" | grep -v '^$' | LC_ALL=C sort)"
expected="$(cd "$project" && find test -name 'test_*.gd' | sed 's|^|res://|' | LC_ALL=C sort)"
check "shards cover every test script" "$expected" "$(printf '%s\n' "$union" | LC_ALL=C sort -u)"
check "no script in two shards" "$(printf '%s\n' "$expected" | wc -l)" "$(printf '%s\n' "$union" | wc -l)"
if printf '%s\n' "$union" | grep -q 'helper.gd\|\.uid$'; then fail "non-test files sharded"; else pass "non-test files left out"; fi

heavy_shards="$(for i in 1 2 3; do run_shard "$i" 3 | grep -cE 'test_(a|b|c)\.gd$' || true; done | tr '\n' ' ')"
check "heavy scripts on separate shards" "1 1 1 " "$heavy_shards"
check "deterministic" "$(run_shard 2 3)" "$(run_shard 2 3)"
if printf '%s\n' "$union" | grep -q 'test_g.gd$'; then pass "unlisted script sharded"; else fail "unlisted script dropped"; fi
check "single shard runs everything" "$expected" "$(run_shard 1 1)"

for args in "0 3" "4 3" "x 3" "1" "1 0"; do
  rc=0
  # shellcheck disable=SC2086
  run_shard $args >/dev/null || rc=$?
  check "usage error exits 2 ($args)" 2 "$rc"
done
rc=0
COVERAGE_SHARD_TEST_ROOT="$project" COVERAGE_SHARD_WEIGHTS="$tmp/none.tsv" "$SHARDS" 1 2 >/dev/null 2>&1 || rc=$?
check "missing weights file exits 2" 2 "$rc"

# --- merge-lcov.sh -------------------------------------------------------------
printf 'SF:scripts/a.gd\nDA:1,0\nDA:2,3\nDA:10,0\nLF:3\nLH:1\nend_of_record\nSF:scripts/z.gd\nLF:0\nLH:0\nend_of_record\n' > "$tmp/one.info"
printf 'SF:scripts/a.gd\nDA:1,2\nDA:2,0\nDA:3,0\nLF:3\nLH:1\nend_of_record\nSF:scripts/b.gd\nDA:5,1\nLF:1\nLH:1\nend_of_record\n' > "$tmp/two.info"
want="$(printf 'SF:scripts/a.gd\nDA:1,2\nDA:2,3\nDA:3,0\nDA:10,0\nLF:4\nLH:2\nend_of_record\nSF:scripts/b.gd\nDA:5,1\nLF:1\nLH:1\nend_of_record\nSF:scripts/z.gd\nLF:0\nLH:0\nend_of_record')"
check "merge sums hits, keeps every line, recomputes LF/LH" "$want" "$("$MERGE" "$tmp/one.info" "$tmp/two.info")"
sed -n '8,12p' "$tmp/two.info" > "$tmp/b.info"
check "merging one report reproduces it" "$(cat "$tmp/b.info")" "$("$MERGE" "$tmp/b.info")"

printf 'SF:scripts/a.gd\nDA:1,x\nend_of_record\n' > "$tmp/bad.info"
printf 'SF:scripts/a.gd\nBRDA:1,0,0,1\nend_of_record\n' > "$tmp/branch.info"
printf 'SF:scripts/a.gd\nDA:1,1\n' > "$tmp/open.info"
: > "$tmp/empty.info"
for case in bad branch open empty; do
  rc=0
  "$MERGE" "$tmp/one.info" "$tmp/$case.info" >/dev/null 2>&1 || rc=$?
  check "merge fails on a $case report" 1 "$rc"
done
rc=0
"$MERGE" >/dev/null 2>&1 || rc=$?
check "merge usage error exits 2" 2 "$rc"

# --- coverage-shard-weights.sh -------------------------------------------------
cat > "$tmp/run1.log" <<'EOF'
Coverage	UNKNOWN STEP	2026-12-31T23:59:50.0000000Z setup line
Coverage	UNKNOWN STEP	2026-12-31T23:59:55.0000000Z res://test/unit/test_a.gd
Coverage	UNKNOWN STEP	2026-12-31T23:59:58.0000000Z    * test_something
Coverage	UNKNOWN STEP	2027-01-01T00:00:05.0000000Z res://test/unit/test_b.gd
Coverage	UNKNOWN STEP	2027-01-01T00:00:06.0000000Z        [1] backtrace (res://test/unit/test_b.gd:12)
Coverage	UNKNOWN STEP	2027-01-01T00:01:05.0000000Z killed
EOF
cat > "$tmp/run2.log" <<'EOF'
Coverage	UNKNOWN STEP	2026-12-01T10:00:00.0000000Z res://test/unit/test_a.gd
Coverage	UNKNOWN STEP	2026-12-01T10:00:30.0000000Z res://test/unit/test_c.gd
Coverage	UNKNOWN STEP	2026-12-01T10:00:31.0000000Z done
EOF
want="$(printf 'res://test/unit/test_a.gd\t30\nres://test/unit/test_b.gd\t60\nres://test/unit/test_c.gd\t1')"
check "weights from log stamps, largest wins" "$want" "$("$WEIGHTS" "$tmp/run1.log" "$tmp/run2.log")"
rc=0
"$WEIGHTS" "$tmp/empty.info" >/dev/null 2>&1 || rc=$?
check "weights exit 2 when no script lines" 2 "$rc"

# --- the repo's weights file ---------------------------------------------------
stale="$(cut -f1 "$CI_DIR/coverage-shard-weights.tsv" | while IFS= read -r script; do
  [ -f "$REPO_ROOT/${script#res://}" ] || echo "$script"
done)"
if [ -z "$stale" ]; then
  pass "repo weights list only existing scripts"
else
  fail "repo weights list missing scripts (regenerate with coverage-shard-weights.sh): $stale"
fi

if [ "$FAILURES" -ne 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all passed"
