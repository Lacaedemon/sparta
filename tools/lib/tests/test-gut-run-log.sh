#!/usr/bin/env bash
# Unit test for tools/lib/gut-run-log.sh: a test run that stops midway must fail and
# say that it was cut short.
#
#   1. the helper on logs: cut short, finished, nothing started, coloured output, and
#      a last script that had not reached its first test
#   2. tools/check.sh `test` and `coverage` on a scratch project with a fake Godot,
#      whatever status the cut-short run ends with
#
# No real Godot, no network. Run by tools/check.sh's shell_tests check.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
FAILURES=0

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

ok() { echo "ok: $1"; }
fail() { echo "FAIL: $1"; FAILURES=$((FAILURES + 1)); }

# has <what> <text> <pattern> / lacks <what> <text> <pattern>
has() { case "$2" in *"$3"*) ok "$1" ;; *) fail "$1 (no '$3' in: $2)" ;; esac; }
lacks() { case "$2" in *"$3"*) fail "$1 (found '$3')" ;; *) ok "$1" ;; esac; }

# shellcheck source=../gut-run-log.sh
. "$REPO_ROOT/tools/lib/gut-run-log.sh"

# --- 1. the helper -----------------------------------------------------------
cat > "$tmp/cut.log" <<'EOF'
res://test/unit/test_first.gd
* test_one
res://test/unit/test_second.gd
* test_two
* test_three
ERROR: BUG: Unreferenced static string to 0: servers
EOF
{ grep -v BUG "$tmp/cut.log"; printf 'Totals\nScripts               2\nTests                 3\n'; } > "$tmp/whole.log"
printf 'Godot Engine v4.7\n' > "$tmp/nothing.log"
printf 'res://test/unit/test_first.gd\n    - [Script skipped]:  on purpose\n[GUT ERROR]:  Nothing was run.\n' > "$tmp/skipped.log"
printf '\033[4mres://test/unit/test_first.gd\033[0m\n\033[32m* test_one\033[0m\n' > "$tmp/coloured.log"
printf 'res://test/unit/test_first.gd\n* test_one\nres://test/unit/test_second.gd\n' > "$tmp/between.log"

if said="$(gut_run_cut_short "$tmp/cut.log")"; then ok "a run with no totals is cut short"; else fail "a run with no totals is cut short"; fi
has "names how many scripts had started" "$said" "started 2 test script(s)"
has "names the last script and test" "$said" "res://test/unit/test_second.gd, at test_three."

for finished in whole nothing skipped; do
  if said="$(gut_run_cut_short "$tmp/$finished.log")"; then fail "$finished: not cut short"; else ok "$finished: not cut short"; fi
  if [ -z "$said" ]; then ok "$finished: says nothing"; else fail "$finished: says nothing"; fi
done

said="$(gut_run_cut_short "$tmp/coloured.log")" || fail "coloured output is read"
has "coloured output is read" "$said" "res://test/unit/test_first.gd, at test_one."

said="$(gut_run_cut_short "$tmp/between.log")" || fail "stopped between two scripts"
has "stopped between two scripts" "$said" "test_second.gd."
lacks "the earlier script's test is not put down to the last one" "$said" "test_one"

# --- 2. tools/check.sh -------------------------------------------------------
project="$tmp/project"
mkdir -p "$project/addons/gut"
cp -r "$REPO_ROOT/tools" "$project/tools"
printf 'config/features=PackedStringArray("4.7")\n' > "$project/project.godot"
cat > "$tmp/godot" <<'EOF'
#!/usr/bin/env bash
case " $* " in
  *" --version "*) echo "4.7.stable.official.5b4e0cb0f" ;;
  *gut_cmdln*) cat "$FAKE_LOG"; exit "$FAKE_STATUS" ;;
esac
EOF
chmod +x "$tmp/godot"

# run_check <check> <log> <status> -- sets $status and $said
run_check() {
  status=0
  said="$(FAKE_LOG="$2" FAKE_STATUS="$3" GODOT_BIN="$tmp/godot" SPARTA_CHECK_TEST_LIST='' \
    SPARTA_CHECK_COVERAGE_TEST_LIST='' bash "$project/tools/check.sh" "$1" 2>&1)" || status=$?
}

for check in test coverage; do
  for ending in 0 1 124 137 139; do
    run_check "$check" "$tmp/cut.log" "$ending"
    if [ "$status" -ne 0 ]; then ok "$check: a cut-short run ending with $ending fails"; else fail "$check: a cut-short run ending with $ending fails"; fi
    has "$check: and says it was cut short ($ending)" "$said" "The run was cut short"
  done
  run_check "$check" "$tmp/cut.log" 124
  has "$check: the time limit is named" "$said" "timed out after"
  run_check "$check" "$tmp/cut.log" 137
  lacks "$check: a kill from outside is not put down to the time limit alone" "$said" "timed out after"
  has "$check: a kill from outside is named" "$said" "something outside killed it"
  run_check "$check" "$tmp/nothing.log" 0
  if [ "$status" -ne 0 ]; then ok "$check: a run that starts nothing fails"; else fail "$check: a run that starts nothing fails"; fi
  has "$check: and says nothing was loaded" "$said" "zero test scripts loaded"
done

run_check test "$tmp/whole.log" 0
if [ "$status" -eq 0 ]; then ok "test: a finished run passes"; else fail "test: a finished run passes ($said)"; fi
run_check test "$tmp/whole.log" 1
if [ "$status" -ne 0 ]; then ok "test: a finished run with a failing test fails"; else fail "test: a finished run with a failing test fails"; fi
lacks "test: and is not called cut short" "$said" "cut short"

if [ "$FAILURES" -ne 0 ]; then
  echo "$FAILURES check(s) failed."
  exit 1
fi
echo "All checks passed."
