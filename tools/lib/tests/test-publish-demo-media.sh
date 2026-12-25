#!/usr/bin/env bash
# Unit tests for tools/ci/publish-demo-media.sh, against a bare repository on disk.
# Run: bash tools/lib/tests/test-publish-demo-media.sh
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
publish="$here/../../ci/publish-demo-media.sh"
fail=0
ok() { echo "ok: $1"; }
bad() { echo "FAIL: $1"; fail=1; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
git init -q --bare "$tmp/hub.git"
git -C "$tmp/hub.git" config uploadpack.allowFilter true
url="file://$tmp/hub.git"
names() { git -C "$tmp/hub.git" ls-tree --name-only media | sort | tr '\n' ' '; }
export PUBLISH_WAIT_MAX=1

# The first clip makes the branch.
printf 'one' > "$tmp/a.gif"
printf '\r\nraw \0 bytes\r\n' > "$tmp/a.mp4"
bash "$publish" "$url" media 7 "demo: PR 7" "$tmp/a.gif=pr-7-aaa.gif" "$tmp/a.mp4=pr-7-aaa.mp4" > "$tmp/log"
[ "$(names)" = "README.md pr-7-aaa.gif pr-7-aaa.mp4 " ] && ok "the first clip makes the branch" \
	|| bad "first clip: $(names)"
git -C "$tmp/hub.git" show media:pr-7-aaa.mp4 | cmp -s - "$tmp/a.mp4" && ok "bytes arrive unchanged" \
	|| bad "the file on the branch differs from the one published"

# A new push replaces this PR's files, and only this PR's.
bash "$publish" "$url" media 77 "demo: PR 77" "$tmp/a.gif=pr-77-ccc.gif" > "$tmp/log"
bash "$publish" "$url" media 7 "demo: PR 7" "$tmp/a.gif=pr-7-bbb.gif" > "$tmp/log"
[ "$(names)" = "README.md pr-7-bbb.gif pr-77-ccc.gif " ] && ok "only this PR's old files go" \
	|| bad "after a second push: $(names)"

# The same files again change nothing.
before=$(git -C "$tmp/hub.git" rev-parse media)
bash "$publish" "$url" media 7 "demo: PR 7" "$tmp/a.gif=pr-7-bbb.gif" > "$tmp/log"
[ "$before" = "$(git -C "$tmp/hub.git" rev-parse media)" ] && ok "a rerun adds no commit" \
	|| bad "a rerun made a commit"

# Eight PRs publish at the same moment: every clip arrives.
pids=()
for n in 101 102 103 104 105 106 107 108; do
	PUBLISH_ATTEMPTS=40 bash "$publish" "$url" media "$n" "demo: PR $n" "$tmp/a.gif=pr-$n-ddd.gif" \
		> "$tmp/log.$n" 2>&1 &
	pids+=($!)
done
all=1
for p in "${pids[@]}"; do wait "$p" || all=0; done
count=$(names | tr ' ' '\n' | grep -c '^pr-10[1-8]-ddd.gif$' || true)
if [ "$all" = 1 ] && [ "$count" = 8 ]; then ok "eight at once all arrive"
else bad "eight at once: $count arrived"; tail -n 3 "$tmp"/log.*; fi
[[ "$(names)" == *"pr-77-ccc.gif"* ]] && ok "nobody else's clip is lost" || bad "a clip was lost: $(names)"

# The list of files cannot be read: nothing is pushed, so nobody's clip goes.
before=$(git -C "$tmp/hub.git" rev-parse media)
mkdir "$tmp/bin"
real=$(command -v git)
printf '#!/bin/sh\nfor a; do [ "$a" != read-tree ] || exit 1; done\nexec "%s" "$@"\n' "$real" > "$tmp/bin/git"
chmod +x "$tmp/bin/git"
if PATH="$tmp/bin:$PATH" PUBLISH_ATTEMPTS=1 bash "$publish" "$url" media 9 "demo: PR 9" \
		"$tmp/a.gif=pr-9-eee.gif" > "$tmp/log" 2>&1; then
	bad "a list that could not be read was reported as published"
elif [ "$before" = "$(git -C "$tmp/hub.git" rev-parse media)" ]; then
	ok "nothing is pushed when the list of files cannot be read"
else bad "clips were lost when the list could not be read: $(names)"; fi

# A branch nobody may push to: it gives up and says so.
printf '#!/bin/sh\nexit 1\n' > "$tmp/hub.git/hooks/pre-receive"
chmod +x "$tmp/hub.git/hooks/pre-receive"
if PUBLISH_ATTEMPTS=2 PUBLISH_WAIT_MAX=0 bash "$publish" "$url" media 9 "demo: PR 9" \
		"$tmp/a.gif=pr-9-eee.gif" > "$tmp/log" 2>&1; then
	bad "a refused push was reported as published"
elif grep -q '::error::could not publish the demo to media after 2 tries' "$tmp/log"; then
	ok "it fails when every try is refused"
else bad "no message about the refused tries"; fi

exit "$fail"
