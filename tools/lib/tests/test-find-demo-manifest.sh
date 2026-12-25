#!/usr/bin/env bash
# Unit test for tools/ci/find-demo-manifest.sh, run against a throwaway git repo.
#
#   1. an added manifest is found; so is a modified one, and a renamed one
#   2. added wins over modified, and the first alphabetically among several added
#   3. no manifest fails, also when the base holds demos/demo.json or older manifests
#   4. the templates, and a manifest the PR deletes, do not count
#   5. a skip manifest needs a reason; any other needs input or replay, at the top level
#   6. a manifest that is not JSON fails
#   7. one merged to the base after the PR forked does not count
#   8. a base that does not exist is an error of its own (exit 2)
#
# No network. Run by tools/check.sh's shell_tests check.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FIND="$(cd "$SCRIPT_DIR/../../ci" && pwd)/find-demo-manifest.sh"
FAILURES=0
CLIP='{"input": "demos/inputs/a.json"}'

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
git init -q -b main .
git config user.email t@example.com
git config user.name t
mkdir demos
echo "$CLIP" > demos/demo.json
echo "$CLIP" > demos/demo.50.json
echo "$CLIP" > demos/demo.example.json
echo "$CLIP" > demos/demo.skip.example.json
git add . && git commit -qm seed

topic() { git checkout -q -B topic main; }
commit() { git add -A && git commit -qm change --allow-empty; }
write() { printf '%s\n' "$2" > "demos/$1"; }

# expect <label> <exit code> <path on stdout, or text to find on stderr>
expect() {
  local label="$1" want_code="$2" want="$3" out code=0
  commit
  out="$("$FIND" "${BASE:-main}" topic 2>"$tmp/.git/err")" || code=$?
  if [ "$want_code" -eq 0 ]; then
    [ "$code" -eq 0 ] && [ "$out" = "$want" ] && { echo "ok: $label"; return; }
  else
    [ "$code" -eq "$want_code" ] && [ -z "$out" ] && grep -qF -- "$want" "$tmp/.git/err" \
      && { echo "ok: $label"; return; }
  fi
  echo "FAIL: $label: exit $code, stdout '$out', stderr:"
  cat "$tmp/.git/err"
  FAILURES=$((FAILURES + 1))
}

topic; write demo.77.json "$CLIP"
expect "an added manifest" 0 demos/demo.77.json

topic; write demo.50.json '{"replay": "demos/b.json"}'
expect "a modified manifest" 0 demos/demo.50.json

topic; git mv demos/demo.50.json demos/demo.51.json
expect "a renamed manifest" 0 demos/demo.51.json

topic; write demo.50.json '{"replay": "demos/b.json"}'; write demo.77.json "$CLIP"
expect "added before modified" 0 demos/demo.77.json

topic; write demo.78.json "$CLIP"; write demo.77.json "$CLIP"
expect "first alphabetically among several" 0 demos/demo.77.json
grep -qF '::warning::' "$tmp/.git/err" || { echo "FAIL: no warning for several"; FAILURES=$((FAILURES + 1)); }

topic; echo code > code.gd
expect "no manifest" 1 "adds no demo manifest"

topic; write demo.json '{"replay": "demos/b.json"}'
expect "the old shared pointer does not count" 1 "adds no demo manifest"

topic; write demo.example.json '{"replay": "demos/b.json"}'; write demo.skip.example.json '{"skip": true}'
expect "the templates do not count" 1 "adds no demo manifest"

topic; git rm -q demos/demo.50.json
expect "a deleted manifest does not count" 1 "adds no demo manifest"

topic; write demo.77.json '{"skip": true, "reason": "tools only"}'
expect "a skip with a reason" 0 demos/demo.77.json

topic; write demo.77.json '{"skip": true}'
expect "a skip without a reason" 1 'needs "input" or "replay"'

topic; write demo.77.json '{"manifest": {"skip": true, "reason": "nested"}}'
expect "a nested skip" 1 'needs "input" or "replay"'

topic; write demo.77.json '{"caption": "no clip named"}'
expect "neither input nor replay" 1 'needs "input" or "replay"'

topic; write demo.77.json '{"input": '
expect "not JSON" 1 "not a valid demo manifest"

topic; echo code > code.gd; commit
git checkout -q -b later main; write demo.99.json "$CLIP"; commit; git checkout -q topic
BASE=later expect "one merged to the base later does not count" 1 "adds no demo manifest"

topic; write demo.77.json "$CLIP"
BASE=nowhere expect "an unknown base" 2 "Cannot compare"

if [ "$FAILURES" -gt 0 ]; then
  echo "$FAILURES test(s) failed"
  exit 1
fi
echo "all find-demo-manifest tests passed"
