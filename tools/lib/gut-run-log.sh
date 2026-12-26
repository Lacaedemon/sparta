# tools/lib/gut-run-log.sh -- shared helper: read the log of a GUT run.
#
# Sourced by tools/check.sh; not executable on its own.
#
# Why: GUT prints its totals only when it reaches the end. A run that is ended from
# outside stops in the middle of whatever test it had reached and prints none. Godot
# may then write "BUG: Unreferenced static string to 0", which reads like a fault in
# that test. Naming the state of the run sends the reader to the right question.

# gut_ran_tests <log> -- true when GUT's own end-of-run summary confirms it actually
# loaded script files ("Scripts   N" with N > 0), not just that the process exited
# cleanly with no error marker. An aborted run (e.g. addons/gut/version_conversion.gd's
# class_name guard stopping gut_cmdln's _init before a single test file loads) can still
# exit 0 and print no error marker, so a "no errors" log alone proves nothing ran. This
# covers every way the suite can come back empty, whatever its cause.
gut_ran_tests() {
  local log="$1" scripts
  scripts="$(grep -E '^Scripts[[:space:]]+[0-9]+' "$log" | tail -1 | awk '{print $2}')"
  [ -n "$scripts" ] && [ "$scripts" -gt 0 ]
}

# gut_run_cut_short <log> -- true when GUT started at least one test script and never
# reached its end: it printed no totals, nor the "Nothing was run." that takes their
# place when every script was skipped. Says so on stdout, with how many scripts had
# started and the last script and test it named. Prints nothing when it returns false.
gut_run_cut_short() {
  local log="$1" esc plain started count last_script last_test
  if gut_ran_tests "$log"; then
    return 1
  fi
  # GUT colours its output unless told not to.
  esc="$(printf '\033')"
  plain="$(sed "s/${esc}\[[0-9;]*m//g; s/^[[:space:]]*//; s/[[:space:]]*$//" "$log")"
  if printf '%s\n' "$plain" | grep -E '^\[GUT ERROR\]:[[:space:]]+Nothing was run\.' >/dev/null; then
    return 1
  fi
  started="$(printf '%s\n' "$plain" | grep -E '^res://test/.*\.gd$')" || return 1
  count="$(printf '%s\n' "$started" | wc -l | tr -d ' ')"
  last_script="$(printf '%s\n' "$started" | tail -n 1)"
  # Only a test of the last script counts: that script may have stopped before its first.
  last_test="$(printf '%s\n' "$plain" | awk '
    /^res:\/\/test\/.*\.gd$/ { test = "" }
    /^\* test_/ { test = $2 }
    END { print test }')"
  printf '%s\n' "The run was cut short: GUT never printed its totals, so the tests after this point did not run."
  printf '%s\n' "It had started $count test script(s). The last one was $last_script${last_test:+, at $last_test}."
  printf '%s\n' "That test is where the run stood, not necessarily what stopped it: a closed terminal, a"
  printf '%s\n' "tool's time limit or a killed process looks the same. Run that script alone to tell them apart."
}

# gut_run_killed <what> <secs> <status> <log> -- the message for a run that run_bounded
# says was killed. Status 124 is its time limit. 137 is a SIGKILL, which is either the
# follow-up to that limit or somebody else's (out of memory, `kill -9`).
gut_run_killed() {
  local what="$1" secs="$2" status="$3" log="$4"
  if [ "$status" -eq 124 ]; then
    printf '%s\n' "$what timed out after ${secs}s and was killed (no orphan left behind)."
  else
    printf '%s\n' "$what was killed (status $status): it passed its limit of ${secs}s, or something outside killed it."
  fi
  gut_run_cut_short "$log" || true
}
