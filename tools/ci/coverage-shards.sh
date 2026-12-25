#!/usr/bin/env bash
# Print the GUT test scripts one shard of the sharded coverage run executes.
#
# The instrumented suite outgrew a single job's budget, so test-coverage.yml splits
# it across parallel jobs and merges their lcov reports. godot-ci.yml splits its plain
# run into parallel parts with this same planner. Every shard instruments all
# of res://scripts, so the merged report is the same as one full run's.
#
# Scripts are found the way GUT finds them under -gdir=res://test -ginclude_subdirs
# (every test_*.gd below test/), so a new test file always lands in some shard. They
# are spread by longest-processing-time-first: heaviest script first, each to the
# shard with the least weight so far (ties to the lower index, then by path), which
# keeps the heavy files apart and is deterministic. Weights come from
# tools/ci/coverage-shard-weights.tsv (regenerate it with
# tools/ci/coverage-shard-weights.sh); a script without one weighs
# COVERAGE_SHARD_DEFAULT_WEIGHT seconds (default 60), more than most scripts, so a
# new heavy file is not stacked onto an already heavy shard.
#
# Usage: tools/ci/coverage-shards.sh <shard-index> <shard-count>
#        Index counts from 1. Prints res:// paths, one per line, sorted; prints
#        each shard's total weight to stderr.
# Env:   COVERAGE_SHARD_WEIGHTS         weights file (default: the .tsv beside this script)
#        COVERAGE_SHARD_DEFAULT_WEIGHT  weight for an unlisted script (default 60)
#        COVERAGE_SHARD_TEST_ROOT       project root holding test/ (default: this repo)
# Exit:  0; 2 on a usage error, a missing or empty weights file, or no test scripts.
set -euo pipefail

usage() {
  echo "usage: $0 <shard-index> <shard-count>" >&2
  exit 2
}

[ "$#" -eq 2 ] || usage
index="$1"
count="$2"
case "$index$count" in *[!0-9]*|'') usage ;; esac
{ [ "$count" -ge 1 ] && [ "$index" -ge 1 ] && [ "$index" -le "$count" ]; } || usage

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="${COVERAGE_SHARD_TEST_ROOT:-$(cd "$script_dir/../.." && pwd)}"
weights_file="${COVERAGE_SHARD_WEIGHTS:-$script_dir/coverage-shard-weights.tsv}"
default_weight="${COVERAGE_SHARD_DEFAULT_WEIGHT:-60}"

if [ ! -s "$weights_file" ]; then
  echo "weights file missing or empty: $weights_file" >&2
  exit 2
fi

scripts="$(cd "$root" && find test -type f -name 'test_*.gd' | LC_ALL=C sort | sed 's|^|res://|')"
if [ -z "$scripts" ]; then
  echo "no test_*.gd scripts under $root/test" >&2
  exit 2
fi

# Weight each script, order heaviest first (path breaks ties), then assign.
printf '%s\n' "$scripts" \
  | awk -F'\t' -v default_weight="$default_weight" '
      NR == FNR { weight[$1] = $2; next }
      { printf "%s\t%s\n", $1, (($1 in weight) ? weight[$1] : default_weight) }
    ' "$weights_file" - \
  | LC_ALL=C sort -t "$(printf '\t')" -k2,2nr -k1,1 \
  | awk -F'\t' -v count="$count" -v want="$index" '
      {
        best = 1
        for (s = 2; s <= count; s++) if (load[s] < load[best]) best = s
        load[best] += $2
        if (best == want) print $1
      }
      END {
        for (s = 1; s <= count; s++) printf "shard %d/%d: weight %d s\n", s, count, load[s] > "/dev/stderr"
      }
    ' \
  | LC_ALL=C sort
