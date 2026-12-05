#!/usr/bin/env bash
# Derive per-test-script weights for the sharded coverage run from GitHub Actions
# logs of earlier coverage runs.
#
# GUT prints each test script's res:// path on its own line as the script starts,
# and the runner stamps every log line with a UTC time. A script's duration is the
# time from its line to the next script's line (the last script runs to the log's
# last stamp, so a killed run gives a lower bound for it). Given several logs, a
# script's weight is the largest duration any of them shows, so a slow runner or a
# grown test is never under-counted.
#
# The weights only balance the shards (tools/ci/coverage-shards.sh). A stale or
# missing weight makes the shards uneven; it never drops a test.
#
# Usage: tools/ci/coverage-shard-weights.sh <log>... > tools/ci/coverage-shard-weights.tsv
#        Get a log with: gh run view <run-id> --log > run.log
# Output: "<res:// path>\t<whole seconds>" per script, sorted by path.
# Exit:   0, or 2 on a usage error or when no log yields a single script.
set -euo pipefail

if [ "$#" -lt 1 ]; then
  echo "usage: $0 <log>..." >&2
  exit 2
fi

weights="$(awk '
  # Seconds since 1970-01-01 for an ISO stamp, days from the civil-date formula
  # (mawk has no mktime).
  function epoch(stamp,    y, m, d, era, yoe, doy, doe, days) {
    y = substr(stamp, 1, 4) + 0; m = substr(stamp, 6, 2) + 0; d = substr(stamp, 9, 2) + 0
    if (m <= 2) y -= 1
    era = int(y / 400)
    yoe = y - era * 400
    doy = int((153 * (m + (m > 2 ? -3 : 9)) + 2) / 5) + d - 1
    doe = yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy
    days = era * 146097 + doe - 719468
    return days * 86400 + substr(stamp, 12, 2) * 3600 + substr(stamp, 15, 2) * 60 + substr(stamp, 18)
  }
  function close_open_script(end_time,    seconds) {
    if (open_script == "") return
    seconds = end_time - open_start
    if (seconds > weight[open_script]) weight[open_script] = seconds
    open_script = ""
  }
  FNR == 1 { close_open_script(last_time) }
  {
    if (!match($0, /[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9](\.[0-9]+)?Z/)) next
    now = epoch(substr($0, RSTART, RLENGTH - 1))
    last_time = now
    rest = substr($0, RSTART + RLENGTH)
    sub(/^ /, "", rest)
    sub(/[ \t\r]+$/, "", rest)
    if (rest !~ /^res:\/\/test\/[^ ]+\.gd$/) next
    close_open_script(now)
    open_script = rest
    open_start = now
    if (!(rest in weight)) weight[rest] = 0
  }
  END {
    close_open_script(last_time)
    for (script in weight) printf "%s\t%d\n", script, weight[script] + 0.5
  }
' "$@" | LC_ALL=C sort)"

if [ -z "$weights" ]; then
  echo "no test script lines found in: $*" >&2
  exit 2
fi
printf '%s\n' "$weights"
