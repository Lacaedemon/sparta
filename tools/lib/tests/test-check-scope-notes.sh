#!/usr/bin/env bash
# Unit test for tools/lib/check-scope-notes.sh and the two notes tools/check.sh prints with it,
# run against a throwaway git repo.
#
#   1. a check that reads committed lines says so when its files have uncommitted edits
#   2. a hand-written list of checks that leaves out one the diff calls for names it
#   3. neither note appears when there is nothing to say, and neither changes the exit status
#
# No network, no Godot. Run by tools/check.sh's shell_tests check.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
FAILURES=0
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

ok() { echo "ok: $1"; }
fail() { echo "FAIL: $1"; FAILURES=$((FAILURES + 1)); }
has() { case "$2" in *"$3"*) ok "$1" ;; *) fail "$1: no '$3' in: $2" ;; esac; }
lacks() { case "$2" in *"$3"*) fail "$1: found '$3' in: $2" ;; *) ok "$1" ;; esac; }

repo="$tmp/repo"
mkdir -p "$repo/scripts" "$repo/docs"
cp -r "$REPO_ROOT/tools" "$repo/tools"
printf 'extends Node\n' > "$repo/scripts/Old.gd"
printf 'Old text.\n' > "$repo/docs/a.md"
git -C "$repo" init -q -b main
git -C "$repo" config user.email t@example.com
git -C "$repo" config user.name t
git -C "$repo" add -A
git -C "$repo" commit -qm seed
git -C "$repo" checkout -q -b topic

# run <check>... -- sets $status and $said
run() {
  status=0
  said="$(SPARTA_CHECK_COMMENTS_BASE=main bash "$repo/tools/check.sh" "$@" 2>&1)" || status=$?
}
commit() { git -C "$repo" add -A; git -C "$repo" commit -qm "$1"; }

run comments units
lacks "a clean tree on its base: no uncommitted edits" "$said" "uncommitted"
lacks "a clean tree on its base: nothing left out" "$said" "was not asked for"

printf 'var a := 1\n' >> "$repo/scripts/Old.gd"
run comments units
has "an edited script: comments says so" "$said" "comments: 1 file(s) with uncommitted edits"
has "an edited script: units says so" "$said" "units: 1 file(s) with uncommitted edits"
has "an edited script: chars is called for" "$said" "chars was not asked for, but this diff calls for it (scripts/Old.gd)"
lacks "an edited script is not a new one" "$said" "file_length was not asked for"
lacks "no Markdown in the diff" "$said" "markdown was not asked for"
if [ "$status" -eq 0 ]; then ok "the notes do not fail the run"; else fail "the notes do not fail the run"; fi

commit edit
printf 'extends Node\n' > "$repo/scripts/New.gd"
run file_length
has "a script not yet tracked counts as uncommitted" "$said" "file_length: 1 file(s) with uncommitted edits"
commit new
run comments units
lacks "once committed there is nothing uncommitted" "$said" "uncommitted"
has "a new script calls for file_length" "$said" "file_length was not asked for, but this diff calls for it (scripts/New.gd)"

printf 'New text.\n' >> "$repo/docs/a.md"
# Called directly: the Markdown check itself fetches its scripts from the network.
said="$(warn() { printf '%s\n' "$1"; }; . "$repo/tools/lib/check-scope-notes.sh"; note_uncommitted_edits "$repo" markdown)"
has "the Markdown note claims no more than its splice search" "$said" \
  "markdown: 1 file(s) with uncommitted edits. Its search for spliced list items reads committed lines"
commit docs
run comments units chars file_length
has "a Markdown change calls for markdown" "$said" "markdown was not asked for, but this diff calls for it (docs/a.md)"
has "and for own_links" "$said" "own_links was not asked for"
lacks "a check that ran is not named" "$said" "comments was not asked for"

. "$repo/tools/lib/check-scope-notes.sh"
warn() { echo "$*"; }
said="$(note_uncommitted_edits "$repo" validate test lint coverage)"
if [ -z "$said" ]; then ok "a check that reads the working tree says nothing"; else fail "a check that reads the working tree says nothing: $said"; fi

if [ "$FAILURES" -gt 0 ]; then
  echo "$FAILURES failure(s)"
  exit 1
fi
echo "All check-scope-notes tests passed."
