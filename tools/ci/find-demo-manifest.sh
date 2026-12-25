#!/usr/bin/env bash
# Print the demo manifest (demos/demo.<slug>.json) a pull request brings with it.
#
# A manifest counts only if the PR itself adds or modifies it. There is no shared
# pointer or default battle to fall back on: a stand-in would describe some other
# change under this PR's name. A PR that brings none, or whose manifest names neither
# a clip nor a reason for having none, fails here with a message saying what to add.
#
# Manifests the PR adds come before ones it only modifies, so a PR that also corrects
# an older manifest still shows its own demo. Among several of a kind, the first
# alphabetically wins, with a warning. A renamed manifest counts as added
# (--no-renames). The two templates (demo.example.json, demo.skip.example.json) never
# count.
#
# Usage: tools/ci/find-demo-manifest.sh <base-ref> <head-ref>
#        Run from the repository root with <head-ref>'s files checked out.
# Output: the manifest's path on stdout; notes and errors on stderr, as GitHub
#         workflow commands.
# Exit:   0 found, 1 none or an unusable one, 2 usage error or no diff to read.
set -euo pipefail

if [ "$#" -ne 2 ]; then
  echo "usage: $0 <base-ref> <head-ref>" >&2
  exit 2
fi
base="$1"
head="$2"

touched() {
  git diff --name-only --no-renames --diff-filter="$1" "$base...$head" -- 'demos/demo.*.json'
}

if ! added="$(touched A)" || ! modified="$(touched M)"; then
  echo "::error::Cannot compare $head with $base, so this PR's demo manifest cannot be found." >&2
  exit 2
fi

found="$(printf '%s\n%s\n' "$added" "$modified" \
  | sed -e '/^$/d' -e '/^demos\/demo\.example\.json$/d' -e '/^demos\/demo\.skip\.example\.json$/d')"

if [ -z "$found" ]; then
  echo "::error::This PR adds no demo manifest. Commit demos/demo.<slug>.json (slug = the issue or PR number) naming a clip that shows the change, or one with \"skip\": true and a \"reason\" when no recorded battle can show it. See demos/README.md." >&2
  exit 1
fi

manifest="${found%%$'\n'*}"
if [ "$found" != "$manifest" ]; then
  echo "::warning::This PR touches several demos/demo.*.json manifests; using $manifest (added before modified, then alphabetical)." >&2
fi

# A mistyped or nested key would otherwise read as "nothing asked for".
if ! usable="$(jq -r '
    def named: type == "string" and length > 0;
    if .skip == true then ((.reason | named) or (.caption | named))
    else ((.input | named) or (.replay | named)) end' "$manifest")"; then
  echo "::error file=$manifest::$manifest is not a valid demo manifest (see the parse error above)." >&2
  exit 1
fi
if [ "$usable" != true ]; then
  echo "::error file=$manifest::$manifest needs \"input\" or \"replay\" at its top level, or \"skip\": true with a \"reason\". See demos/README.md." >&2
  exit 1
fi

echo "$manifest"
