#!/usr/bin/env bash
# Merge the lcov reports of the sharded coverage run into one report.
#
# Each shard instruments every script under res://scripts and runs a subset of the
# tests, so the shards report the same files and lines with different hit counts.
# A line's merged count is the sum of its counts; a line any shard lists is kept, so
# a line only one shard instrumented still counts as coverable. LF and LH are
# recomputed from the merged DA lines. Only SF, DA, LF, LH and end_of_record are
# read, which is all test/post_run_hook.gd writes; any other record fails the merge
# rather than being dropped.
#
# Usage: tools/ci/merge-lcov.sh <lcov.info>... > merged.info
# Output: files sorted by path, lines in numeric order, in post_run_hook.gd's format.
# Exit:   0; 1 on a malformed or empty input; 2 on a usage error.
set -euo pipefail

if [ "$#" -lt 1 ]; then
  echo "usage: $0 <lcov.info>..." >&2
  exit 2
fi
for report in "$@"; do
  if [ ! -s "$report" ]; then
    echo "missing or empty lcov report: $report" >&2
    exit 1
  fi
done

merged="$(awk '
  function fail(message) {
    printf "%s:%d: %s\n", FILENAME, FNR, message > "/dev/stderr"
    failed = 1
    exit 1
  }
  FNR == 1 && current != "" { fail("previous file ended inside a record") }
  /^SF:/ {
    if (current != "") fail("SF inside a record")
    current = substr($0, 4)
    files[current] = 1
    next
  }
  /^DA:/ {
    if (current == "") fail("DA outside a record")
    split(substr($0, 4), field, ",")
    if (field[1] !~ /^[0-9]+$/ || field[2] !~ /^[0-9]+$/) fail("malformed DA line")
    key = current SUBSEP (field[1] + 0)
    hits[key] += field[2]
    next
  }
  /^(LF|LH):/ { next }
  /^end_of_record$/ {
    if (current == "") fail("end_of_record outside a record")
    current = ""
    next
  }
  /^[ \t\r]*$/ { next }
  { fail("unexpected lcov record: " $0) }
  END {
    if (failed) exit 1
    if (current != "") { FILENAME = "(end)"; fail("last file ended inside a record") }
    for (key in hits) {
      split(key, part, SUBSEP)
      printf "%s\t%d\t%d\n", part[1], part[2], hits[key]
    }
    for (file in files) printf "%s\t0\t-1\n", file
  }
' "$@" | LC_ALL=C sort -t "$(printf '\t')" -k1,1 -k2,2n | awk -F'\t' '
  function finish() {
    if (file == "") return
    printf "LF:%d\nLH:%d\nend_of_record\n", lines, hit
  }
  $1 != file { finish(); file = $1; lines = 0; hit = 0; printf "SF:%s\n", file }
  $3 >= 0 {
    printf "DA:%d,%d\n", $2, $3
    lines++
    if ($3 > 0) hit++
  }
  END { finish() }
')"

if [ -z "$merged" ]; then
  echo "no lcov records in: $*" >&2
  exit 1
fi
printf '%s\n' "$merged"
