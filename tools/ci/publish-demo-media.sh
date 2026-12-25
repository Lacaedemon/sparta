#!/usr/bin/env bash
# Publish one PR's demo files onto the shared media branch, in place of the PR's older ones.
#
#   publish-demo-media.sh <repo-url> <branch> <pr> <message> <file>=<name>...
#
# Each <file> goes to the branch's root as <name>. Every other file the branch holds for this PR
# (pr-<pr>-*.gif, .mp4 and .state.json) goes.
#
# Many PRs publish to the one branch, and a push is refused when another got in between the read of
# the branch's tip and the push. So the time between the two is kept short: the clips already on the
# branch are never downloaded or checked out, only the list of them, and a refused push is tried again
# on the new tip after a short wait of random length. Nothing is forced, so no other PR's clip is lost.
#
# Settings: PUBLISH_ATTEMPTS (default 12), PUBLISH_WAIT_MAX seconds between two tries (default 5).
set -euo pipefail

if [ "$#" -lt 5 ]; then
	echo "usage: $0 <repo-url> <branch> <pr> <message> <file>=<name>..." >&2
	exit 2
fi
url=$1 branch=$2 pr=$3 message=$4
shift 4
attempts=${PUBLISH_ATTEMPTS:-12}
wait_max=${PUBLISH_WAIT_MAX:-5}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
git init -q "$work"
g() { git -C "$work" "$@"; }
g config user.name "github-actions[bot]"
g config user.email "41898282+github-actions[bot]@users.noreply.github.com"
g remote add origin "$url"
# Take commits and lists of files only; a clip's own bytes are fetched by nobody here.
g config remote.origin.promisor true
g config remote.origin.partialclonefilter blob:none

# The new files are stored once, outside the tries.
blobs=()
for pair in "$@"; do
	file=${pair%%=*} name=${pair#*=}
	blobs+=("$(g hash-object -w --no-filters "$(realpath "$file")") $name")
done

# Lay this PR's files on the branch's tip as it stands now, and push. Fails when the push is refused.
# Every step returns on failure by itself: "set -e" does nothing inside a function that is called as a
# condition, and going on after a failed read of the list would publish a branch without the others' clips.
publish_once() {
	local heads tip="" parent=() tree commit entry readme
	heads=$(g ls-remote --heads origin "refs/heads/$branch") || return 1
	if [ -n "$heads" ]; then
		g fetch -q --depth 1 --filter=blob:none origin "refs/heads/$branch" || return 1
		tip=$(g rev-parse FETCH_HEAD) || return 1
		parent=(-p "$tip")
		g read-tree "$tip" || return 1
	else
		echo "Media branch '$branch' not found; creating it."
		g read-tree --empty || return 1
		readme=$(printf '# Demo media\n\nGameplay GIFs (silent) and MP4s (with sound) that %s posts to PRs.\n' \
			"\`.github/workflows/demo-video.yml\`" | g hash-object -w --stdin) || return 1
		g update-index --add --cacheinfo "100644,$readme,README.md" || return 1
	fi
	g ls-files -- "pr-$pr-*.gif" "pr-$pr-*.mp4" "pr-$pr-*.state.json" \
		| g update-index --force-remove --stdin || return 1
	for entry in "${blobs[@]}"; do
		g update-index --add --cacheinfo "100644,${entry%% *},${entry#* }" || return 1
	done
	tree=$(g write-tree --missing-ok) || return 1
	if [ -n "$tip" ] && [ "$tree" = "$(g rev-parse "$tip^{tree}")" ]; then
		echo "nothing new to publish"
		return 0
	fi
	commit=$(g commit-tree "$tree" ${parent[@]+"${parent[@]}"} -m "$message") || return 1
	g push -q origin "$commit:refs/heads/$branch"
}

for attempt in $(seq "$attempts"); do
	if publish_once; then
		echo "published on try $attempt"
		exit 0
	fi
	echo "try $attempt failed (most likely another PR published first)"
	if [ "$attempt" -lt "$attempts" ] && [ "$wait_max" -gt 0 ]; then
		sleep $((RANDOM % wait_max + 1))
	fi
done
echo "::error::could not publish the demo to $branch after $attempts tries"
exit 1
