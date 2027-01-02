#!/usr/bin/env bash
# tools/check.sh — run Sparta's CI checks locally, before you push.
#
# This mirrors the gating checks in .github/workflows/ so you can reproduce a CI
# pass (or failure) on your own machine without waiting on the runners:
#
#   validate  Godot import — loads the whole project (autoloads, class_name
#             globals, cross-script references) and fails on any script/parse
#             error. Mirrors .github/workflows/godot-ci.yml.
#   test      GUT unit suite, run headlessly. Mirrors godot-ci.yml.
#   chars     Curly quotes, en/em dashes, and multiplication signs: whole-tree in
#             the docs (*.qmd, *.R, *.md), and diff-scoped to added lines in code
#             (*.gd, *.sh) so pre-existing occurrences elsewhere in the repo don't
#             fail every future run. Mirrors
#             .github/workflows/check-non-standard-chars.yml and
#             check-comment-citations.yml.
#   comments  Issue/PR-number citations (#123) in GDScript comments — CLAUDE.md's
#             "no issue-number references" rule (TODO(#N):/FIXME(#N): excepted).
#             Scoped to this diff's own added lines, not a whole-tree grep, so
#             pre-existing citations elsewhere in the repo don't fail every
#             future run. Mirrors .github/workflows/check-comment-citations.yml.
#   units     Units-convention lint (docs/units-convention.md): no runtime
#             metric->world conversions outside the allowed boundaries, no new
#             bare wu literals documented by metric comments. Diff-scoped to
#             added lines like `comments`, sharing its base resolution. Mirrors
#             the units step in check-comment-citations.yml.
#   file_length
#             Caps NEW scripts/*.gd files (added by this diff, not existing ones) at 100
#             lines, on the modularity/maintainability grounds one-function-per-file rules
#             are usually written for (a hard budget for genuinely new files, not an
#             existing CLAUDE.md rule in this repo -- see tools/README.md's file_length
#             entry for the fuller rationale). Diff-scoped like `comments`/`units`, sharing their base
#             resolution: a whole-tree gate would fail on the 167 of 274 tracked *.gd files
#             that already exceed 100 lines. Scoped to scripts/, not test/ (this repo's
#             test files deliberately group many test functions per file).
#   coverage  GUT suite instrumented for line coverage; writes coverage/lcov.info.
#             Mirrors .github/workflows/test-coverage.yml. Slower than `test`, so
#             not in the default set (run it explicitly or via "all"); the overall
#             number never gates, only patch_coverage does.
#   patch_coverage
#             Local approximation of Codecov's codecov/patch check: what fraction
#             of THIS diff's added scripts/*.gd lines are covered. Fails when
#             that fraction is below the effective target (auto: the project-wide
#             total, like codecov/patch's own `target: auto`; override with
#             SPARTA_CHECK_PATCH_COVERAGE_TARGET). Also checks that files with
#             added executable lines have coverage records: warns on known
#             excluded autoloads and fails if an uninstrumented file has
#             added executable lines (guarding against the coverage
#             instrumenter's block counter losing the rest of a file,
#             e.g. to a bracket inside a multiline string).
#             Regenerates coverage/lcov.info fresh (runs `coverage` as a
#             dependency), so it's slow -- not in the default set. Run it before
#             pushing a scripts/ change rather than discovering a codecov/patch
#             failure after a ~15-20 min CI round trip.
#   lint      GDScript style lint via gdtoolkit's gdlint, if it's installed (pip install
#             gdtoolkit). Config in .gdlintrc, tuned to this repo's actual conventions --
#             see that file's own header for the full rationale. Runs over every tracked
#             *.gd file (not diff-scoped): the baseline is clean, so this is simpler than a
#             diff-scoped check and any finding is unambiguously new. Not in
#             the default set (run it explicitly or via "all"); mirrors
#             .github/workflows/check-gdlint.yml.
#   own_links This repo's own github.com/Lacaedemon/sparta/{blob,tree}/main/<path> links, checked
#             against the tracked tree (tools/ci/check-own-blob-links.sh). lychee.toml
#             excludes those URLs, so this keeps a deleted or renamed target failing.
#             Offline and fast; mirrors .github/workflows/check-own-blob-links.yml.
#   links     Markdown link-check with lychee, if it's installed. Mirrors
#             .github/workflows/check-links.yml. Needs network; not in the
#             default set (run it explicitly or via "all").
#   demo_defects
#             Deterministic defect scan of THIS diff's changed demo declaration files:
#             a scripted-input script (demos/inputs/*.json) gets a FULL state dump run
#             through DemoDefects (the formation defect metrics plus the script's own
#             declared `expect` assertions), and a changed replay sidecar
#             (demos/*.defects.json -- see demos/README.md's "Sidecar declarations"
#             section) gets its `expect`/`defect_exemptions` shape validated, plus the
#             same dump-and-analyze pass against its paired replay when this tree
#             carries tools/demo/DemoStateSink.gd (otherwise the replay-sidecar
#             analyzer pass runs in CI's sweep instead). Drives a real headless battle
#             per changed script/replay, so not in the default set. Mirrors the demo
#             workflow's defect-scan step.
#   shell_tests
#             Runs every tools/lib/tests/test-*.sh with bash and fails if any exits
#             non-zero. No Godot needed, so it's fast and in the default set.
#   markdown  The BLOCKING Markdown checks CI runs from Morrison-Lab/gha: lint-markdown.yml's
#             list-item merge splices on lines added since the base (diff-scoped, committed
#             changes only, like CI) and blank lines splitting a table (whole tracked tree),
#             plus check-new-line-breaks.yml's missing semantic line breaks on the same
#             added lines and on those of the website's *.qmd pages. Runs gha's own Node and Python scripts, fetched on first use
#             into .check-cache/ at the commit SPARTA_CHECK_GHA_REF (default v3) resolves
#             to. In the default set, but skips unless this diff touches *.md or *.qmd (only
#             the line-break check reads *.qmd); name it to run it regardless. The Node checks
#             skip when node is missing, the line-break check when python3 is.
#
# Usage:
#   tools/check.sh                 # default set: validate, test, chars, comments, units, file_length, shell_tests, markdown, own_links
#   tools/check.sh test chars      # only the named checks, in the given order
#   tools/check.sh all             # every check (links included if lychee is present)
#   tools/check.sh -l | --list     # list the available checks
#   tools/check.sh -h | --help     # this help
#
# Environment:
#   GODOT_BIN    Godot 4.7 binary (default: godot). On macOS, e.g.
#                /Applications/Godot.app/Contents/MacOS/Godot
#   GUT_VERSION  GUT release vendored into addons/gut when it's missing
#                (default: v9.7.0). Keep in sync with godot-ci.yml and
#                test/README.md.
#   SPARTA_ALLOW_GODOT_VERSION_MISMATCH
#                Set to 1 to run even when GODOT_BIN's major.minor differs from
#                the version project.godot targets. Off by default, because a
#                mismatch reports as parse errors from the vendored GUT rather
#                than as a version problem -- see require_matching_godot_version.
#   SPARTA_CHECK_VALIDATE_TIMEOUT / SPARTA_CHECK_TEST_TIMEOUT /
#   SPARTA_CHECK_COVERAGE_TIMEOUT
#                Per-check hard timeouts in seconds for the Godot runs (defaults
#                900 / 7200 / 5400). Generous hang-detectors, not perf gates: a
#                run that hits one was never going to finish, and killing it
#                stops an orphaned Godot process from piling up on the machine.
#   SPARTA_CHECK_TEST_LIST
#                As SPARTA_CHECK_COVERAGE_TEST_LIST below, for the plain `test` check.
#                godot-ci.yml uses it to run the suite in parallel parts.
#   SPARTA_CHECK_COVERAGE_TEST_LIST
#                File of res:// test script paths, one per line. When set, the
#                `coverage` check runs only those scripts (GUT's -gtest, with
#                .gutconfig.json's whole-directory default switched off) and fails
#                unless every listed script started. test-coverage.yml uses it to
#                run one shard of the suite (tools/ci/coverage-shards.sh). Unset:
#                the whole suite, as before.
#   SPARTA_CHECK_COVERAGE_REPORT
#                Path to an existing lcov report. When set, `patch_coverage` gates
#                against that report instead of regenerating coverage/lcov.info,
#                and fails if it is missing or empty. test-coverage.yml points it at
#                the shards' merged report (tools/ci/merge-lcov.sh).
#   SPARTA_DUMP_STATE_TIMEOUT
#                Hard timeout in seconds (default 300) for the demo_defects check's
#                replay-sidecar state dump. Same variable tools/demo/dump-state.sh and
#                website/tools/dump-demo-states.sh already read for the identical
#                purpose, reused here rather than adding a fourth timeout name.
#   SPARTA_GODOT_PREFLIGHT_LIMIT
#                Warn when more than this many Godot processes are already
#                running before the checks start (default 5) — the early signal
#                of an orphan leak building up.
#   SPARTA_CHECK_COMMENTS_BASE
#                Commit-ish the `comments`, `units`, `file_length`, and `markdown` checks diff HEAD
#                against to find *new* lines/files to scan (default: tries origin/main,
#                then main; CI sets this per-event — see check-comment-citations.yml). When no
#                base can be resolved, the check skips rather than scanning the
#                whole tree.
#   SPARTA_CHECK_GHA_REF
#                Morrison-Lab/gha ref whose lint-markdown and check-new-line-breaks
#                checkers the `markdown` check runs (default: v3, matching both
#                workflows' pin; older tags lack files it needs). Its diff base is SPARTA_CHECK_COMMENTS_BASE's.
#   SPARTA_CHECK_WINDOWS_MAX_PATH
#                On Windows, the Windows-path length (default: 260) at which the
#                `markdown` check refuses to run the line-break checker on a changed
#                file it could not read. 0 disables the guard (long paths enabled).
#   SPARTA_CHECK_MAX_NEW_FILE_LINES
#                Line-count cap for the `file_length` check (default: 100).
#   SPARTA_CHECK_PATCH_COVERAGE_BASE
#                Same, for the `patch_coverage` check's diff base (default:
#                tries origin/main, then main).
#   SPARTA_CHECK_PATCH_COVERAGE_TARGET
#                Fixed pass/fail threshold (percent, e.g. 90) for the
#                `patch_coverage` check. Default: unset, which mirrors
#                codecov/patch's `target: auto` — the project-wide line
#                coverage computed from the regenerated coverage/lcov.info.
#
# Exit status is non-zero if any selected check fails, so it drops straight into
# a pre-push hook or a `&&` chain.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="${PROJECT_ROOT:-$(cd "$SCRIPT_DIR/.." && pwd)}"
GODOT_BIN="${GODOT_BIN:-godot}"
# Keep in sync with .github/workflows/godot-ci.yml and test/README.md.
GUT_VERSION="${GUT_VERSION:-v9.7.0}"

# Hard per-check budgets (seconds) for the Godot invocations, so a hung run is
# killed instead of surviving as an orphaned process. See the header for the
# rationale; override via the SPARTA_CHECK_*_TIMEOUT variables above.
VALIDATE_TIMEOUT="${SPARTA_CHECK_VALIDATE_TIMEOUT:-900}"
TEST_TIMEOUT="${SPARTA_CHECK_TEST_TIMEOUT:-7200}"
COVERAGE_TIMEOUT="${SPARTA_CHECK_COVERAGE_TIMEOUT:-5400}"
# How every GUT run is clocked: one 1/60 s physics tick per frame, as fast as the machine
# can step. Paced by the wall clock instead (Godot's default, headless too), a test that
# plays a battle waits out every tick of it in real time.
GUT_CLOCK=(--fixed-fps 60)
# Same variable/default tools/demo/dump-state.sh and website/tools/dump-demo-states.sh
# use for their own headless dump runs; reused here for demo_defects' replay-sidecar
# dump so all three stay in sync under one override.
DUMP_TIMEOUT="${SPARTA_DUMP_STATE_TIMEOUT:-300}"

# shellcheck source=lib/run-bounded.sh
. "$SCRIPT_DIR/lib/run-bounded.sh"
# shellcheck source=lib/godot-import-lock.sh
. "$SCRIPT_DIR/lib/godot-import-lock.sh"
# shellcheck source=lib/demo-defect-metrics.sh
. "$SCRIPT_DIR/lib/demo-defect-metrics.sh"
# shellcheck source=lib/isolated-user-dir.sh
. "$SCRIPT_DIR/lib/isolated-user-dir.sh"
# shellcheck source=lib/gut-run-log.sh
. "$SCRIPT_DIR/lib/gut-run-log.sh"
# shellcheck source=lib/check-scope-notes.sh
. "$SCRIPT_DIR/lib/check-scope-notes.sh"

DEFAULT_CHECKS=(validate test chars comments units file_length shell_tests markdown own_links)
ALL_CHECKS=(validate test chars comments units file_length shell_tests markdown own_links coverage patch_coverage lint links demo_defects)

# --- pretty output ---------------------------------------------------------
# Colour only when stdout is a terminal and NO_COLOR isn't set. Per the NO_COLOR
# spec, any value (including empty) disables colour, so test for presence, not
# emptiness.
if [ -t 1 ] && [ -z "${NO_COLOR+x}" ]; then
  C_RESET=$'\033[0m'; C_BOLD=$'\033[1m'
  C_RED=$'\033[31m'; C_GREEN=$'\033[32m'; C_YELLOW=$'\033[33m'; C_BLUE=$'\033[36m'
else
  C_RESET=""; C_BOLD=""; C_RED=""; C_GREEN=""; C_YELLOW=""; C_BLUE=""
fi

section() { printf '\n%s== %s ==%s\n' "$C_BOLD$C_BLUE" "$1" "$C_RESET"; }
info()    { printf '%s\n' "$1"; }
warn()    { printf '%s%s%s\n' "$C_YELLOW" "$1" "$C_RESET"; }
err()     { printf '%s%s%s\n' "$C_RED" "$1" "$C_RESET" >&2; }

# Every Godot this run starts gets an empty user folder, so no check can read or write
# the player's own settings.cfg. Refuse to go on without one.
isolate_godot_user_dir || { err "could not create an isolated user folder"; exit 1; }

# Per-check results, kept in parallel indexed arrays (not an associative array,
# so this stays compatible with the Bash 3.2 that ships on macOS).
RESULT_NAMES=()
RESULT_STATUSES=()

# set_result <name> <status> — record/overwrite a check's status.
set_result() {
  local name="$1" status="$2" i
  if [ ${#RESULT_NAMES[@]} -gt 0 ]; then
    for i in "${!RESULT_NAMES[@]}"; do
      if [ "${RESULT_NAMES[$i]}" = "$name" ]; then
        RESULT_STATUSES[$i]="$status"
        return
      fi
    done
  fi
  RESULT_NAMES+=("$name")
  RESULT_STATUSES+=("$status")
}

# get_result <name> — print a check's status (empty string if unset).
get_result() {
  local name="$1" i
  if [ ${#RESULT_NAMES[@]} -gt 0 ]; then
    for i in "${!RESULT_NAMES[@]}"; do
      if [ "${RESULT_NAMES[$i]}" = "$name" ]; then
        printf '%s' "${RESULT_STATUSES[$i]}"
        return
      fi
    done
  fi
}

# --- helpers ---------------------------------------------------------------

usage() { sed -n '2,/^set /{/^set /d;s/^# \{0,1\}//;p}' "$0"; }

list_checks() {
  info "Available checks:"
  info "  validate   Godot import / script-validation (godot-ci.yml)"
  info "  test       GUT unit suite (godot-ci.yml)"
  info "  chars      non-standard characters in docs (*.qmd, *.R, *.md) and new code lines (*.gd, *.sh)"
  info "  comments   issue/PR-number citations in NEW GDScript comment lines (check-comment-citations.yml)"
  info "  units      units-convention lint on NEW GDScript lines (docs/units-convention.md)"
  info "  file_length  caps NEW scripts/*.gd files at 100 lines (see tools/README.md's file_length entry)"
  info "  shell_tests  runs every tools/lib/tests/test-*.sh with bash"
  info "  markdown   gha's blocking Markdown checks: list-item splices, table splits, semantic line breaks"
  info "  coverage   instrumented GUT suite -> coverage/lcov.info (test-coverage.yml)"
  info "  patch_coverage  local codecov/patch gate for this diff's scripts/*.gd changes (fails below the effective target)"
  info "  lint       GDScript style lint via gdlint (see .gdlintrc), whole tracked *.gd tree"
  info "  own_links  own-repo github.com blob/tree links checked against the tracked tree (check-own-blob-links.yml)"
  info "  links      Markdown link-check via lychee (check-links.yml)"
  info "  demo_defects  deterministic defect scan of this diff's changed demo input scripts and replay sidecars (demo-video.yml)"
  info ""
  info "Default (no args): ${DEFAULT_CHECKS[*]}"
  info "all              : ${ALL_CHECKS[*]}"
}

have() { command -v "$1" >/dev/null 2>&1; }

require_godot() {
  if ! have "$GODOT_BIN"; then
    err "Godot binary '$GODOT_BIN' not found. Install Godot 4.7 (Standard) or set GODOT_BIN."
    err "See README.md ('Running Godot headlessly') for the download snippet."
    return 1
  fi
  require_matching_godot_version || return 1
}

# The major.minor the project targets, read out of project.godot's config/features
# line (`PackedStringArray("4.7")` -> `4.7`). That array can carry non-version
# entries beside the version, so take the first version-shaped one. Prints nothing
# when the line is absent or holds none, which stands the guard below down rather
# than inventing a mismatch out of an unreadable file.
project_target_godot_version() {
  grep -m1 '^config/features=' "$PROJECT_ROOT/project.godot" 2>/dev/null \
    | grep -oE '"[0-9]+\.[0-9]+"' | head -n1 | tr -d '"'
}

# The full version string GODOT_BIN reports (`4.7.stable.official.5b4e0cb0f`),
# kept whole so the mismatch message can name the build the user actually has.
# Prints nothing if the binary won't report a version this recognizes.
running_godot_version() {
  "$GODOT_BIN" --version 2>/dev/null | grep -oE '^[0-9]+\.[0-9]+[^[:space:]]*' | head -n1
}

# The leading major.minor of a version string (`4.6.3.stable.official.7d41c59c4`
# -> `4.6`), which is the granularity the guard below compares at.
major_minor() {
  printf '%s' "$1" | grep -oE '^[0-9]+\.[0-9]+'
}

# Refuse to run Godot at a different major.minor than the project targets.
#
# A mismatch does not fail cleanly. The vendored GUT release is pinned to match
# the targeted engine, so an older binary cannot parse GUT's own singleton shim,
# and the run dies with SCRIPT ERROR lines from addons/gut/ that
# has_script_errors() reports as a plain FAIL. From the summary that is
# indistinguishable from a real defect in the diff -- the backtrace even points at
# a file the author never touched -- so the natural response is to go hunting
# through their own changes. Failing here instead names the actual cause, and
# costs a version probe rather than the suite's twenty-odd minutes.
#
# Major.minor only: a 4.7.1 binary against a 4.7 target is fine, and pinning the
# patch level would make the guard itself the nuisance. Either version being
# unreadable stands the check down with a warning rather than blocking a run over
# a probe that could not answer.
require_matching_godot_version() {
  if [ "${SPARTA_ALLOW_GODOT_VERSION_MISMATCH:-0}" = "1" ]; then
    return 0
  fi
  local target running
  target="$(project_target_godot_version)"
  running="$(running_godot_version)"
  if [ -z "$target" ]; then
    warn "No target version in project.godot's config/features; skipping the Godot version check."
    return 0
  fi
  if [ -z "$running" ]; then
    warn "'$GODOT_BIN' --version reported no recognizable version; skipping the Godot version check."
    return 0
  fi
  if [ "$target" != "$(major_minor "$running")" ]; then
    err "Godot $running found at '$GODOT_BIN', but project.godot targets $target."
    err "  Point GODOT_BIN at a $target binary -- see tools/README.md and README.md."
    err "  Left to run, this surfaces as parse errors from addons/gut/, not as a version error."
    err "  Set SPARTA_ALLOW_GODOT_VERSION_MISMATCH=1 to run across versions deliberately."
    return 1
  fi
}

# Vendor GUT into addons/gut if it isn't already there — the same way CI and the
# session-start hook do it (GUT is intentionally not committed). The test files
# extend GutTest, so it must be present before 'validate' imports the project.
ensure_gut() {
  if [ -d "$PROJECT_ROOT/addons/gut" ]; then
    return 0
  fi
  info "Vendoring GUT $GUT_VERSION (not committed; cloned on demand)..."
  # A private temp dir (not a fixed path) so two overlapping runs — e.g. a manual
  # run while an editor task does the same — don't clobber each other's clone.
  local gut_tmp; gut_tmp="$(mktemp -d "${TMPDIR:-/tmp}/sparta-check.XXXXXX")"
  if ! git clone --depth 1 --branch "$GUT_VERSION" \
      https://github.com/bitwes/Gut.git "$gut_tmp" >/dev/null 2>&1; then
    err "Failed to clone GUT $GUT_VERSION."
    rm -rf "$gut_tmp"
    return 1
  fi
  # Install atomically: copy into a staging dir on the same filesystem, then
  # rename it into place. A crash mid-copy then leaves only the staging dir, not a
  # half-populated addons/gut that the early-return check above would treat as a
  # valid install on the next run.
  mkdir -p "$PROJECT_ROOT/addons"
  local staging="$PROJECT_ROOT/addons/.gut-staging.$$"
  rm -rf "$staging"
  if ! cp -r "$gut_tmp/addons/gut" "$staging"; then
    err "Failed to install GUT into addons/gut."
    rm -rf "$gut_tmp" "$staging"
    return 1
  fi
  rm -rf "$gut_tmp"
  # A concurrent run may have installed GUT between the early-return check above
  # and now; if so, use theirs and drop our staging copy. This also sidesteps
  # POSIX `mv`'s "move into an existing directory" behaviour, which would
  # otherwise deposit the staging dir *inside* a valid addons/gut.
  if [ -d "$PROJECT_ROOT/addons/gut" ]; then
    rm -rf "$staging"
    return 0
  fi
  if ! mv "$staging" "$PROJECT_ROOT/addons/gut"; then
    err "Failed to move GUT into addons/gut."
    rm -rf "$staging"
    return 1
  fi
}

# Pre-flight: warn when Godot processes have already piled up — the early
# signal of an orphan leak building up (hung headless runs whose calling shell
# died), and the likely explanation for slow or flaky local runs. Warn-only:
# concurrent sessions legitimately run a few Godot processes, so this never
# fails the checks. Sweep with tools/kill-orphan-godot.ps1 / .sh (see there).
preflight_godot_count() {
  local limit="${SPARTA_GODOT_PREFLIGHT_LIMIT:-5}" count=""
  case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*)
      # MSYS ps can't see native Windows processes; tasklist can. The bracketed
      # pattern keeps grep from matching its own command line.
      count="$(tasklist 2>/dev/null | grep -ci '[g]odot')"
      ;;
    *)
      count="$(ps -eo args= 2>/dev/null | grep -ci '[g]odot')"
      ;;
  esac
  # Unparseable count (no ps/tasklist, unexpected output): skip silently — the
  # pre-flight is best-effort and must never block the checks themselves.
  case "$count" in ''|*[!0-9]*) return 0 ;; esac
  if [ "$count" -gt "$limit" ]; then
    warn "Pre-flight: $count Godot processes are already running (warn limit: $limit)."
    warn "That's the early sign of an orphan leak (hung runs whose shell died) and can starve this run."
    warn "Sweep with tools/kill-orphan-godot.ps1 (Windows) or tools/kill-orphan-godot.sh — dry-run by default."
  fi
}

# --- checks ----------------------------------------------------------------
# Each returns 0 on pass, non-zero on fail.

# has_script_errors <log> — true (and echoes the offending lines to stderr) when
# the log contains a Godot script/parse/compile error marker. Godot doesn't
# reliably turn these into a non-zero process exit code, and GUT's own -gexit
# exit code is no better: a test script that fails to parse is reported via a
# plain print() in test_collector.gd, not through the totals/errors counters
# -gexit derives its exit code from, so the script is silently dropped from the
# run (its tests never counted) while the suite still reports success. Godot
# does print these markers to the log regardless of which command hit them, so
# every check that runs Godot against project or test scripts greps for them.
has_script_errors() {
  local log="$1"
  grep -E "SCRIPT ERROR|Failed to load script|Parse Error|Compile Error|class_names have not been imported" "$log" >&2
}

# ensure_project_imported — run Godot's project import once per invocation, so
# `test`/`coverage` don't silently depend on `validate` having run first.
# Godot's `class_name` globals (GUT's GutTest, GutMain, ... included) and every
# imported asset (the .sample/.oggvorbisstr caches under .godot/imported/) are
# only registered by an --import pass. Skip it and GUT's own class_name guard
# (addons/gut/version_conversion.gd) aborts gut_cmdln's _init before running a
# single test -- but gut_cmdln still exits 0 with zero tests executed, and the
# guard's own error text didn't used to match has_script_errors' patterns
# either (fixed above, as a backstop), so a bare `tools/check.sh test` in a
# fresh checkout used to report PASS having run nothing. Caching the result
# under `_project_imported` means `validate` (or an earlier `test`/`coverage`
# this same invocation) pays for the import once and every later caller reuses
# it for free.
ensure_project_imported() {
  case "$(get_result _project_imported)" in
    pass) return 0 ;;
    fail) return 1 ;;
  esac
  local log; log="$(mktemp)"
  # A timeout is the one exit status that IS meaningful here: a killed run
  # leaves a truncated log with no error markers, which has_script_errors below
  # would wrongly read as a pass.
  # The log is read here, so this always imports: a skipped import has no log to read.
  rm -f "$(godot_import_stamp_path "$PROJECT_ROOT")"
  if ! GODOT_IMPORT_LOG="$log" \
      godot_import_project "$VALIDATE_TIMEOUT" "$GODOT_BIN" "$PROJECT_ROOT" --verbose; then
    err "Godot's import of the project did not run to its end (see above)."
    rm -f "$log"
    set_result _project_imported fail
    return 1
  fi
  # Send the matched error lines to stderr so all of this check's error output
  # (these plus the err() message below) stays on one stream.
  if has_script_errors "$log"; then
    err "Godot reported script/resource errors during import (see above)."
    rm -f "$log"
    set_result _project_imported fail
    return 1
  fi
  rm -f "$log"
  set_result _project_imported pass
  info "Project imported with no script/parse errors."
}

check_validate() {
  require_godot || return 1
  ensure_gut || return 1
  ensure_project_imported || return 1
  # The import pass compiles only what the imported resources reach, so a parse error
  # in a script nothing references at import time (a tools/ helper, a scene-swapped
  # runner's dependency) sails past it and only surfaces at runtime. Sweep-load every
  # .gd to force full compilation; the sweep exits non-zero on any failure (and prints
  # which scripts broke).
  local rc=0
  ( cd "$PROJECT_ROOT" && run_bounded "$VALIDATE_TIMEOUT" \
      "$GODOT_BIN" --headless -s tools/ci/compile_all_scripts.gd ) 2>&1 || rc=$?
  if run_bounded_timed_out "$rc"; then
    err "Script compile sweep timed out after ${VALIDATE_TIMEOUT}s and was killed (no orphan left behind)."
    return 1
  fi
  if [ "$rc" -ne 0 ]; then
    err "One or more scripts failed to compile (see the compile-sweep lines above)."
    return 1
  fi
}

check_test() {
  require_godot || return 1
  ensure_gut || return 1
  # A bare `test` run (no `validate` first, e.g. the first check in a fresh
  # checkout) never imports the project otherwise -- see ensure_project_imported's
  # own comment for why that used to make GUT silently run nothing while still
  # reporting PASS. Cheap when validate/coverage already imported earlier this
  # invocation; ensure_project_imported caches the result.
  ensure_project_imported || return 1
  # If `coverage` (or `patch_coverage`, which internally calls check_coverage)
  # already ran THIS SAME invocation and the GUT suite itself came back clean,
  # reuse that instead of paying for a second full run -- check_coverage's run is
  # a strict superset of what `test` checks (same suite, same pass/fail
  # semantics, plus the identical has_script_errors guard). `main()` reorders the
  # requested checks so a coverage-shaped one runs before `test` whenever both
  # are requested, so this reliably fires instead of racing check ordering.
  #
  # Tracked via the internal `_suite_health` key, NOT `coverage`'s or
  # `patch_coverage`'s own overall pass/fail -- those can fail for reasons that
  # have nothing to do with the suite itself: `patch_coverage` fails when its
  # coverage PERCENTAGE is below target even on a perfectly clean suite run
  # (its main, intended failure mode -- not a corner case), and `coverage` fails
  # if the lcov.info report write itself glitches after a clean run. Either
  # would wrongly report `test` as failed too if this checked their overall
  # result directly. See check_coverage's own set_result calls for where
  # `_suite_health` actually gets recorded. An empty result (neither coverage
  # nor patch_coverage's internal run reached this invocation) falls through to
  # the real run below.
  case "$(get_result _suite_health)" in
    fail)
      err "The coverage-instrumented suite already failed earlier in this run -- not re-running test."
      return 1
      ;;
    pass)
      info "coverage (or patch_coverage) already ran the full suite this invocation -- skipping the redundant plain run."
      return 0
      ;;
  esac
  # gut_cmdln runs the suite without enabling the editor plugin; -gexit makes it
  # exit non-zero if any test fails or errors -- but NOT if a test script fails
  # to parse (see has_script_errors above). Tee the output so the run still
  # streams live, and fail on the same script/parse-error markers
  # check_validate already fails on.
  # The whole suite, or the listed scripts (one part of godot-ci.yml's parallel run); see
  # check_coverage for the empty -gconfig.
  local selection=(-gdir=res://test -ginclude_subdirs)
  local test_list="${SPARTA_CHECK_TEST_LIST:-}" listed=""
  if [ -n "$test_list" ]; then
    listed="$(test_list_entries SPARTA_CHECK_TEST_LIST "$test_list")" || return 1
    selection=(-gconfig= -glog=1 -gdisable_colors "-gtest=$(printf '%s\n' "$listed" | paste -sd, -)")
    info "Running the $(printf '%s\n' "$listed" | wc -l | tr -d ' ') test scripts listed in $test_list."
  fi
  local log; log="$(mktemp)"
  local rc=0
  ( cd "$PROJECT_ROOT" && run_bounded "$TEST_TIMEOUT" \
      "$GODOT_BIN" --headless "${GUT_CLOCK[@]}" -s addons/gut/gut_cmdln.gd \
      "${selection[@]}" -gexit ) 2>&1 | tee "$log"
  rc="${PIPESTATUS[0]}"
  if run_bounded_timed_out "$rc"; then
    err "$(gut_run_killed "GUT suite" "$TEST_TIMEOUT" "$rc" "$log")"
    rm -f "$log"
    return 1
  fi
  # Before the status: a run ended from outside can exit with any status, 0 included.
  local cut_short
  if cut_short="$(gut_run_cut_short "$log")"; then
    err "$cut_short"
    rm -f "$log"
    return 1
  fi
  if [ "$rc" -ne 0 ]; then
    rm -f "$log"
    return "$rc"
  fi
  # A clean exit code alone doesn't prove every test script actually ran --
  # confirm none of them failed to parse/load.
  if has_script_errors "$log"; then
    err "GUT reported script/parse errors during the run (see above) -- at least one"
    err "test script failed to load and its tests were silently skipped, even though"
    err "the suite reported success. Fix the broken script; a passing run must load"
    err "every test script."
    rm -f "$log"
    return 1
  fi
  # Nor does a clean exit + no error markers prove GUT ran anything at all --
  # confirm its own summary reports a non-zero script count.
  if ! gut_ran_tests "$log"; then
    err "GUT's summary reports zero test scripts loaded -- the suite did not"
    err "actually run (see the log above), even though the run exited cleanly"
    err "with no error marker. -gdir/-ginclude_subdirs may have resolved to an"
    err "empty directory."
    rm -f "$log"
    return 1
  fi
  if [ -n "$test_list" ] && ! listed_scripts_ran "$listed" "$log"; then
    rm -f "$log"
    return 1
  fi
  rm -f "$log"
  return 0
}

# test_list_entries <variable> <file> -- print the res:// test scripts listed in <file>,
# which <variable> named (blank lines dropped). Fails on a missing or empty list, or an entry that
# is not a res://test/**/*.gd path: GUT would skip such an entry without saying so.
test_list_entries() {
  local variable="$1" file="$2" entries bad
  if [ ! -s "$file" ]; then
    err "$variable names a missing or empty file: $file"
    return 1
  fi
  entries="$(sed 's/[[:space:]]*$//' "$file" | grep -v '^$')"
  if [ -z "$entries" ]; then
    err "$variable lists no test scripts: $file"
    return 1
  fi
  bad="$(printf '%s\n' "$entries" | grep -vE '^res://test/[^,[:space:]]+\.gd$')"
  if [ -n "$bad" ]; then
    err "$variable has entries that are not res://test/**/*.gd paths:"
    err "$bad"
    return 1
  fi
  printf '%s\n' "$entries"
}

# listed_scripts_ran <entries> <log> -- true when GUT started every listed
# script. GUT prints each script's path on its own line as it starts it; a listed
# path it cannot find is skipped with no error, so a clean exit alone would let a
# shard silently drop its tests.
listed_scripts_ran() {
  local entries="$1" log="$2" started missing
  started="$(sed 's/^[[:space:]]*//; s/[[:space:]]*$//' "$log" | grep -E '^res://test/.*\.gd$' | LC_ALL=C sort -u)"
  missing="$(printf '%s\n' "$entries" | LC_ALL=C sort -u | LC_ALL=C comm -23 - <(printf '%s\n' "$started"))"
  if [ -n "$missing" ]; then
    err "GUT never started these listed test scripts, so their tests did not run:"
    err "$missing"
    return 1
  fi
}

check_coverage() {
  require_godot || return 1
  ensure_gut || return 1
  ensure_project_imported || { set_result _suite_health fail; return 1; }
  # Same run as `test`, plus the GUT pre/post hooks that instrument res://scripts
  # and write an lcov report. Mirrors .github/workflows/test-coverage.yml. Not in
  # the default set -- instrumentation is slower, and only patch_coverage gates. The
  # report lands at coverage/lcov.info (git-ignored); see test/README.md.
  #
  # Tee to a log and check has_script_errors, exactly like check_test does: this
  # run is meant to be a strict superset of `test` (see check_test's own
  # short-circuit, which skips a redundant plain run when this one already passed
  # this invocation) -- it has to catch everything `test` would, not just run the
  # same suite with looser scrutiny.
  # Which scripts to run: the whole suite, or the listed ones (one shard of the
  # sharded CI run). An empty -gconfig stops .gutconfig.json's res://test default
  # from adding the whole directory back, so -glog restates its log level.
  local selection=(-gdir=res://test -ginclude_subdirs)
  local test_list="${SPARTA_CHECK_COVERAGE_TEST_LIST:-}"
  if [ -n "$test_list" ]; then
    local listed
    if ! listed="$(test_list_entries SPARTA_CHECK_COVERAGE_TEST_LIST "$test_list")"; then
      set_result _suite_health fail
      return 1
    fi
    selection=(-gconfig= -glog=1 -gdisable_colors "-gtest=$(printf '%s\n' "$listed" | paste -sd, -)")
    info "Running the $(printf '%s\n' "$listed" | wc -l | tr -d ' ') test scripts listed in $test_list."
  fi
  local log; log="$(mktemp)"
  local rc=0
  ( cd "$PROJECT_ROOT" && COVERAGE_LCOV_FILE=res://coverage/lcov.info \
      run_bounded "$COVERAGE_TIMEOUT" \
      "$GODOT_BIN" --headless "${GUT_CLOCK[@]}" -s addons/gut/gut_cmdln.gd \
      "${selection[@]}" -gexit \
      -gpre_run_script=res://test/pre_run_hook.gd \
      -gpost_run_script=res://test/post_run_hook.gd ) 2>&1 | tee "$log"
  rc="${PIPESTATUS[0]}"
  if run_bounded_timed_out "$rc"; then
    err "$(gut_run_killed "Coverage run" "$COVERAGE_TIMEOUT" "$rc" "$log")"
    rm -f "$log"
    set_result _suite_health fail
    return 1
  fi
  local cut_short
  if cut_short="$(gut_run_cut_short "$log")"; then
    err "$cut_short"
    rm -f "$log"
    set_result _suite_health fail
    return 1
  fi
  if [ "$rc" -ne 0 ]; then
    rm -f "$log"
    set_result _suite_health fail
    return "$rc"
  fi
  if has_script_errors "$log"; then
    err "GUT reported script/parse errors during the coverage run (see above) -- at least"
    err "one test script failed to load and its tests were silently skipped, even though"
    err "the suite reported success. Fix the broken script; a passing run must load"
    err "every test script."
    rm -f "$log"
    set_result _suite_health fail
    return 1
  fi
  if ! gut_ran_tests "$log"; then
    err "GUT's summary reports zero test scripts loaded -- the coverage run did not"
    err "actually run anything (see the log above), even though it exited cleanly"
    err "with no error marker."
    rm -f "$log"
    set_result _suite_health fail
    return 1
  fi
  if [ -n "$test_list" ] && ! listed_scripts_ran "$listed" "$log"; then
    rm -f "$log"
    set_result _suite_health fail
    return 1
  fi
  rm -f "$log"
  # The GUT run itself is clean at this point -- record that under its own key,
  # distinct from this function's overall pass/fail below (which also depends on
  # the lcov write succeeding -- a report-writing glitch there doesn't mean any
  # test failed, so it must not be conflated with suite health; check_test's own
  # short-circuit reads _suite_health specifically to avoid exactly that).
  set_result _suite_health pass
  # The post-run hook reports a failed lcov write with push_error(), which does
  # not make Godot exit non-zero, so a clean exit above doesn't prove the report
  # was written. Confirm the file exists before claiming success.
  if [ ! -s "$PROJECT_ROOT/coverage/lcov.info" ]; then
    err "coverage/lcov.info was not written — see the post_run_hook output above."
    return 1
  fi
  info "Coverage report written to coverage/lcov.info"
}

# resolve_patch_coverage_base — same shape as resolve_comments_base (see there
# for the "why" of each fallback step), kept as its own function/env var rather
# than shared: the two checks diff against a base for unrelated reasons (new
# comment lines vs. newly-added executable lines) and a caller may reasonably
# want to point them at different refs.
resolve_patch_coverage_base() {
  local candidate
  for candidate in "${SPARTA_CHECK_PATCH_COVERAGE_BASE:-}" "origin/main" "main"; do
    [ -n "$candidate" ] || continue
    case "$candidate" in
      0000000000000000000000000000000000000000) continue ;;
    esac
    if ( cd "$PROJECT_ROOT" && git rev-parse --verify --quiet "${candidate}^{commit}" >/dev/null 2>&1 ); then
      printf '%s' "$candidate"
      return 0
    fi
  done
  return 1
}

# check_uninstrumented_patch_lines -- verify that files with added executable
# lines have coverage records in lcov.info. Warns for known uninstrumented
# autoload singletons (test/pre_run_hook.gd EXCLUDE_PATHS), and fails for any
# other file whose executable lines produced 0 instrumented lines (detecting
# the coverage instrumenter's block counter losing the rest of a file, e.g.
# to a bracket inside a multiline string, which it does not tokenize).
check_uninstrumented_patch_lines() {
  local added="$1"
  local lcov="$2"

  # Autoload singletons excluded by test/pre_run_hook.gd cannot be instrumented
  # at runtime in Godot 4 without engine instability. Read the exclusion list
  # directly from test/pre_run_hook.gd when available; fall back to the known list.
  local hook="$PROJECT_ROOT/test/pre_run_hook.gd"
  local excluded_list=""
  if [ -f "$hook" ]; then
    excluded_list="$(sed -n 's/^[[:space:]]*"res:\/\/\(scripts\/[^"]*\.gd\)".*/\1/p' "$hook" | tr '\n' ' ')"
  fi
  if [ -z "$excluded_list" ]; then
    # Fallback duplicated from test/pre_run_hook.gd EXCLUDE_PATHS:
    excluded_list="scripts/Settings.gd scripts/Replay.gd scripts/Sfx.gd "
  fi

  local results
  results="$(awk -v root="$PROJECT_ROOT" -v added="$added" -v excluded="$excluded_list" '
      BEGIN {
        split(excluded, exc, " ")
        for (e in exc) is_excluded[exc[e]] = 1

        n = split(added, rows, "\n")
        for (i = 1; i <= n; i++) {
          if (rows[i] == "") continue
          split(rows[i], parts, ":")
          f = parts[1]
          ln = parts[2] + 0
          added_files[f] = 1
          is_added[f, ln] = 1
        }
      }
      /^SF:/ { cur_file = substr($0, 4); next }
      /^DA:/ { if (cur_file != "") da_count[cur_file]++; next }
      /^LF:/ { if (cur_file != "") lf_count[cur_file] = substr($0, 4) + 0; next }
      END {
        for (f in added_files) {
          # Check if file has NO DA: records (either no SF: record or LF:0)
          if ((da_count[f] + 0) == 0 && (lf_count[f] + 0) == 0) {
            filepath = root "/" f
            exec_count = 0
            ln = 0
            while ((getline line_content < filepath) > 0) {
              ln++
              if ((f, ln) in is_added) {
                if (line_content ~ /^[ \t]*$/) continue
                if (line_content ~ /^[ \t]*#/) continue
                if (line_content ~ /^[ \t]*pass([ \t]+#.*|[ \t]*)$/) continue
                # Skip annotations (@\w), declarations, and function signatures to count added
                # executable lines (const, enum, signal, class_name, extends, static, var, func).
                if (line_content ~ /^(@[A-Za-z_]|(const|enum|signal|class_name|extends|static[ \t]+var|static[ \t]+func|var|func|class)([ \t]|$))/) continue
                exec_count++
              }
            }
            close(filepath)
            if (exec_count > 0) {
              tag = (f in is_excluded) ? "WARN" : "FAIL"
              print tag ":" f ":" exec_count
            }
          }
        }
      }
    ' "$lcov")"

  if [ -z "$results" ]; then
    return 0
  fi

  local item tag file count failed=0
  for item in $results; do
    [ -n "$item" ] || continue
    tag="$(printf '%s' "$item" | cut -d: -f1)"
    file="$(printf '%s' "$item" | cut -d: -f2)"
    count="$(printf '%s' "$item" | cut -d: -f3)"
    if [ "$tag" = "WARN" ]; then
      warn "WARNING: $file has $count added executable line(s) but no instrumented lines in coverage report: it is a thin autoload wrapper whose logic lives in instrumented helpers, so added executable lines belong in a helper."
    else
      err "ERROR: $file has $count added executable line(s) but no instrumented lines in coverage report."
      err "The coverage tool produced no instrumented lines for a file that has executable added lines"
      err "(likely an unbalanced bracket the instrumenter's block counter cannot see past, e.g. inside a multiline string)."
      failed=1
    fi
  done

  if [ "$failed" -ne 0 ]; then
    return 1
  fi
  return 0
}

check_patch_coverage() {
  # Codecov's codecov/patch check, computed locally: what fraction of the lines
  # THIS diff adds under scripts/ (recursively -- campaign/ and any other
  # subdirectory included, same as Godot's coverage instrumentation, which
  # walks the whole tree) are covered by the GUT suite. FAILS when that
  # fraction lands below the effective target, mirroring how the codecov/patch
  # status check itself judges a PR: its default `target: auto` compares patch
  # coverage against the project-wide total, approximated here from the
  # regenerated report's own LH:/LF: records (Codecov uses the PR base's
  # total; the local report is HEAD's -- the closest number available without
  # a second instrumented run, differing only by this diff's own effect on
  # the total). SPARTA_CHECK_PATCH_COVERAGE_TARGET overrides the auto target
  # with a fixed percentage. Not in the default set only because it inherits
  # `coverage`'s ~15-20 min runtime. Run it explicitly, or via `all`, before
  # pushing a scripts/ change.
  #
  # The diff/base checks below run BEFORE the expensive coverage regeneration
  # (not after, as an earlier version of this check did) so a diff with no
  # scripts/ changes -- or no resolvable base -- skips instantly instead of
  # always paying the ~15-20 min instrumented run first only to then discover
  # there was nothing to check.
  local base
  if ! base="$(resolve_patch_coverage_base)"; then
    warn "No base ref to diff against -- skipping patch coverage."
    warn "Set SPARTA_CHECK_PATCH_COVERAGE_BASE, or fetch full history (git fetch --unshallow)."
    set_result patch_coverage skip
    return 0
  fi

  local merge_base head
  merge_base="$(cd "$PROJECT_ROOT" && git merge-base HEAD "$base" 2>/dev/null)"
  head="$(cd "$PROJECT_ROOT" && git rev-parse HEAD 2>/dev/null)"
  if [ -z "$merge_base" ]; then
    warn "No common history with '$base' -- skipping patch coverage."
    set_result patch_coverage skip
    return 0
  fi
  if [ "$merge_base" = "$head" ]; then
    info "HEAD is '$base' (or an ancestor of it) -- no new commits to check."
    return 0
  fi

  local diff
  # ':(glob)scripts/**/*.gd': a bare non-magic pathspec like 'scripts/*.gd'
  # (no ':(glob)' prefix) ALREADY matches every subdirectory too -- this is
  # NOT the same rule as the ':(glob)' magic word (which DOES set
  # FNM_PATHNAME, so '*' does NOT cross '/' without an explicit '**'). Per
  # gitglossary(7)'s own "pathspec" definition (the non-magic case, distinct
  # from its separate "glob" magic-word entry): "the rest of the pathspec is
  # a pattern for the remainder of the pathname. Paths ... will be matched
  # ... using fnmatch(3); in particular, '*' and '?' can match directory
  # separators", with the example "Documentation/*.jpg will match ...
  # including Documentation/chapter_1/figure_1.jpg". Also verified directly
  # against a real scripts/campaign/*.gd-touching commit in this repo's own
  # history (a 3-way `git diff --stat` comparison: no-pathspec, bare
  # 'scripts/*.gd', and ':(glob)scripts/*.gd' -- the first two match
  # identically; the third matches nothing). The explicit ':(glob)' + '**'
  # form here produces the identical match set to the bare form; it's kept
  # only because it states the "recurse into every subdirectory" intent
  # explicitly for a reader who doesn't already know this non-magic-pathspec
  # quirk, not because the simpler form was ever wrong.
  diff="$(cd "$PROJECT_ROOT" && git diff --no-color -U0 "$merge_base" HEAD -- ':(glob)scripts/**/*.gd')"
  if [ -z "$diff" ]; then
    info "No scripts/**/*.gd changes in this diff."
    return 0
  fi

  # Only regenerate coverage/lcov.info if `coverage` hasn't already RUN
  # earlier in THIS SAME invocation (e.g. `tools/check.sh all`, or
  # `tools/check.sh coverage patch_coverage`) -- avoids running the ~15-20 min
  # instrumented suite twice for one invocation. A standalone `patch_coverage`
  # run (the common case: checking one diff before pushing) still always
  # regenerates, since there's no earlier run in this invocation to trust, and
  # a stale report from a previous diff would silently answer the wrong
  # question.
  #
  # Three cases, not two: an EMPTY result (not attempted this invocation) is
  # the only one that should trigger a fresh run here. "pass" reuses the
  # report already on disk. "fail" means `coverage` already ran and failed
  # this same invocation -- re-running it would just pay the full ~15-20 min
  # cost again to fail the same way, so fail fast instead.
  #
  # SPARTA_CHECK_COVERAGE_REPORT names a report produced elsewhere (CI's merged
  # shard report), so nothing is regenerated and that file is the one gated.
  local lcov="$PROJECT_ROOT/coverage/lcov.info"
  if [ -n "${SPARTA_CHECK_COVERAGE_REPORT:-}" ]; then
    lcov="$SPARTA_CHECK_COVERAGE_REPORT"
    if [ ! -s "$lcov" ]; then
      err "SPARTA_CHECK_COVERAGE_REPORT names a missing or empty report: $lcov"
      return 1
    fi
    info "Gating against the existing report $lcov (SPARTA_CHECK_COVERAGE_REPORT)."
  else
    case "$(get_result coverage)" in
      pass) ;;
      fail) err "coverage already failed earlier in this run -- not regenerating."; return 1 ;;
      *)    check_coverage || return 1 ;;
    esac
  fi

  # added_lines: "file:line" for every line this diff ADDS under scripts/ (same
  # "+++ b/<path>" / "@@ ... +<start> @@" tracking check_comments uses, minus
  # its comment-citation filter -- every added line is a candidate here, not
  # just comment ones).
  local added_lines
  added_lines="$(printf '%s\n' "$diff" | awk '
      /^\+\+\+ / { file = substr($0, 7); next }
      /^@@ /     { match($0, /\+[0-9]+/); line = substr($0, RSTART + 1, RLENGTH - 1) + 0; next }
      /^\+/      { print file ":" line; line++; next }
      { next }
    ')"
  if [ -z "$added_lines" ]; then
    info "No added lines in this diff's scripts/*.gd files (deletions only)."
    return 0
  fi

  # Cross-reference added_lines against the lcov DA records: a line present in
  # lcov is "coverable" (Godot's coverage tool instrumented it); coverable-and-
  # hit counts as covered. A line absent from lcov entirely (a comment, a blank
  # line, a declaration the instrumenter skips) is excluded from the
  # denominator -- matching how Codecov itself treats non-executable lines, so
  # this number is directly comparable to the codecov/patch check on GitHub.
  local report
  report="$(awk -v added="$added_lines" '
      BEGIN {
        # arr[file, line] (comma-subscript), not arr[file][line] -- the latter is
        # a GNU-awk-only true-nested-array extension; the comma form (which awk
        # folds into one string key via SUBSEP) is POSIX and works on the BSD/mawk
        # awk macOS ships, matching the no-GNU-extras portability target the rest
        # of this file targets (see tools/README.md).
        n = split(added, rows, "\n")
        for (i = 1; i <= n; i++) {
          split(rows[i], parts, ":")
          is_added[parts[1], parts[2]] = 1
        }
      }
      /^SF:/ { file = substr($0, 4); next }
      /^DA:/ {
        split(substr($0, 4), parts, ",")
        ln = parts[1]; count = parts[2]
        if ((file, ln) in is_added) {
          coverable[file]++
          total_coverable++
          if (count + 0 > 0) {
            hit[file]++
            total_hit++
          } else {
            missing[file] = missing[file] (missing[file] == "" ? "" : ",") ln
          }
        }
        next
      }
      END {
        for (f in coverable) {
          printf "%-55s %6d/%-6d  missing: %s\n", f, hit[f]+0, coverable[f], missing[f]
        }
        if (total_coverable == 0) {
          print "NO_COVERABLE_LINES"
        } else {
          printf "TOTAL %d/%d %.2f\n", total_hit, total_coverable, (100.0 * total_hit / total_coverable)
        }
      }
    ' "$lcov")"

  if ! check_uninstrumented_patch_lines "$added_lines" "$lcov"; then
    return 1
  fi

  if printf '%s' "$report" | grep -q '^NO_COVERABLE_LINES$'; then
    info "This diff's added lines are all outside what Godot's coverage tool instruments"
    info "(comments, blank lines, declarations) -- nothing to report."
    return 0
  fi

  printf '%s\n' "$report" | grep -v '^TOTAL '
  local total_line pct fraction
  total_line="$(printf '%s\n' "$report" | grep '^TOTAL ')"
  pct="$(printf '%s' "$total_line" | awk '{print $NF}')"
  fraction="$(printf '%s' "$total_line" | awk '{print $2}')"

  # Effective target, mirroring codecov/patch's default `target: auto` (see
  # the header comment): the project-wide line coverage from the report just
  # regenerated, unless SPARTA_CHECK_PATCH_COVERAGE_TARGET pins a fixed one.
  local target target_src
  if [ -n "${SPARTA_CHECK_PATCH_COVERAGE_TARGET:-}" ]; then
    case "$SPARTA_CHECK_PATCH_COVERAGE_TARGET" in
      *[!0-9.]*|'') err "SPARTA_CHECK_PATCH_COVERAGE_TARGET must be a bare percentage number, got '${SPARTA_CHECK_PATCH_COVERAGE_TARGET}'."; return 1 ;;
    esac
    target="$SPARTA_CHECK_PATCH_COVERAGE_TARGET"
    target_src="SPARTA_CHECK_PATCH_COVERAGE_TARGET"
  else
    target="$(awk -F: '/^LH:/ { h += $2 } /^LF:/ { f += $2 } END { if (f > 0) printf "%.2f", 100.0 * h / f }' "$lcov")"
    target_src="auto: project-wide total from coverage/lcov.info"
  fi
  if [ -z "$target" ]; then
    info ""
    info "Patch coverage: ${fraction} = ${pct}%"
    warn "Could not compute an auto target (no LH:/LF: records in $lcov) -- not gating."
    return 0
  fi

  info ""
  info "Patch coverage: ${fraction} = ${pct}%  (target: ${target}% -- ${target_src})"
  info "(Codecov's codecov/patch check computes the same metric server-side against this PR's base;"
  info "this is a local approximation -- see tools/README.md.)"
  if ! awk -v p="$pct" -v t="$target" 'BEGIN { exit !(p + 0 >= t + 0) }'; then
    err "Patch coverage ${pct}% is below the target ${target}% -- codecov/patch would fail this diff."
    err "Cover the missing lines listed above, or see tools/README.md ('Checking patch coverage"
    err "before you push') for the structurally-hard-to-cover escape hatch."
    return 1
  fi
}

# resolve_comments_base -- print the first candidate commit-ish that both (a) is
# non-empty and not git's all-zero "no such commit" sentinel (the value a push
# event's `before` takes on a brand-new branch), and (b) actually resolves in
# this checkout, or fail if none do. Candidates, in order: an explicit
# SPARTA_CHECK_COMMENTS_BASE override (CI sets this per-event -- see
# check-comment-citations.yml), then origin/main, then a local main branch --
# the same "best available" fallback a developer's own checkout would have.
resolve_comments_base() {
  local candidate
  for candidate in "${SPARTA_CHECK_COMMENTS_BASE:-}" "origin/main" "main"; do
    [ -n "$candidate" ] || continue
    case "$candidate" in
      0000000000000000000000000000000000000000) continue ;;
    esac
    if ( cd "$PROJECT_ROOT" && git rev-parse --verify --quiet "${candidate}^{commit}" >/dev/null 2>&1 ); then
      printf '%s' "$candidate"
      return 0
    fi
  done
  return 1
}

check_chars() {
  # Flag curly quotes, en/em dashes, and the multiplication sign:
  # 1. Whole-tree scan across tracked docs (*.qmd, *.R, *.md) which are kept plain-ASCII.
  # 2. Diff-scoped scan on ADDED lines in code files (*.gd, *.sh), so new code complies
  #    without a mass rewrite of pre-existing comments/strings elsewhere in the tree.
  #
  # The flagged characters are U+2018/2019 (' '), U+201C/201D (" "),
  # U+2013/2014 (en/em dash), and U+00D7 (multiplication sign).
  #
  # The canonical list of banned characters is defined in tools/ci/banned_chars.json,
  # keeping local check.sh and CI (Morrison-Lab/gha/check-non-standard-chars) in sync.
  #
  # Matching is done with `grep -F` over the literal UTF-8 byte sequences (built
  # via printf's octal escapes) rather than `grep -P '\x{...}'`: -P is a GNU
  # extension absent from the BSD grep that ships on macOS, whereas fixed-string
  # byte matching is portable and needs no special locale.
  local lsq rsq ldq rdq endash emdash times
  lsq="$(printf '\342\200\230')"; rsq="$(printf '\342\200\231')"
  ldq="$(printf '\342\200\234')"; rdq="$(printf '\342\200\235')"
  endash="$(printf '\342\200\223')"; emdash="$(printf '\342\200\224')"
  # U+00D7 MULTIPLICATION SIGN. Defined in tools/ci/banned_chars.json.
  times="$(printf '\303\227')"

  # Run the synchronization check if python3 is available
  if have python3; then
    if ! python3 "$PROJECT_ROOT/tools/ci/verify_banned_chars.py" >/dev/null 2>&1; then
      warn "banned_chars sync check reported a mismatch in tools/ci/banned_chars.json"
    fi
  fi

  # 1. Whole-tree scan of tracked docs (*.qmd, *.R, *.md)
  local files=()
  while IFS= read -r -d '' f; do
    files+=("$f")
  done < <(cd "$PROJECT_ROOT" && git ls-files -z '*.qmd' '*.R' '*.md')

  if [ ${#files[@]} -gt 0 ]; then
    local out
    out="$(cd "$PROJECT_ROOT" && grep -nF \
        -e "$lsq" -e "$rsq" -e "$ldq" -e "$rdq" -e "$endash" -e "$emdash" \
        -e "$times" \
        "${files[@]}" 2>/dev/null)"
    if [ -n "$out" ]; then
      # Two file types, two remedies for U+00D7: this scans *.R as well as *.qmd, and
      # &times; is only meaningful in the latter. Pandoc renders a \uXXXX escape literally
      # in .qmd prose, so that is NOT a valid substitute there -- but it is the right form
      # in an R string literal.
      err "Non-standard characters found in docs (straight quotes and ASCII '-'; for U+00D7: x or * in .R, &times; in .qmd prose):"
      printf '%s\n' "$out" >&2
      return 1
    fi
  fi

  # 2. Diff-scoped scan of added lines in source/script files (*.gd, *.sh)
  local base
  if ! base="$(resolve_comments_base)"; then
    warn "No base ref to diff against (shallow checkout, no 'main'/'origin/main',"
    warn "or a brand-new branch with no shared history) -- skipping diff-scoped code scan."
    warn "Set SPARTA_CHECK_COMMENTS_BASE, or fetch full history (git fetch --unshallow)."
    info "Docs are free of curly quotes / en-em dashes / multiplication signs (verified against tools/ci/banned_chars.json)."
    return 0
  fi

  local merge_base head
  merge_base="$(cd "$PROJECT_ROOT" && git merge-base HEAD "$base" 2>/dev/null)"
  head="$(cd "$PROJECT_ROOT" && git rev-parse HEAD 2>/dev/null)"
  if [ -z "$merge_base" ]; then
    warn "No common history with '$base' -- skipping diff-scoped code scan."
    info "Docs are free of curly quotes / en-em dashes / multiplication signs (verified against tools/ci/banned_chars.json)."
    return 0
  fi
  if [ "$merge_base" = "$head" ]; then
    info "HEAD is '$base' (or an ancestor of it) -- no new commits to check for code lines."
    info "Docs are free of curly quotes / en-em dashes / multiplication signs (verified against tools/ci/banned_chars.json)."
    return 0
  fi

  local diff
  diff="$(cd "$PROJECT_ROOT" && git diff --no-color -U0 "$merge_base" HEAD -- '*.gd' '*.sh')"
  if [ -z "$diff" ]; then
    info "No new code lines in this diff (*.gd, *.sh)."
    info "Docs are free of curly quotes / en-em dashes / multiplication signs (verified against tools/ci/banned_chars.json)."
    return 0
  fi

  local added_code_lines code_out
  added_code_lines="$(printf '%s\n' "$diff" | awk '
      /^\+\+\+ / { file = substr($0, 7); next }
      /^@@ /     { match($0, /\+[0-9]+/); line = substr($0, RSTART + 1, RLENGTH - 1) + 0; next }
      /^\+/      { print file ":" line ":" substr($0, 2); line++; next }
      { next }
    ')"
  if [ -n "$added_code_lines" ]; then
    code_out="$(printf '%s\n' "$added_code_lines" | grep -F \
        -e "$lsq" -e "$rsq" -e "$ldq" -e "$rdq" -e "$endash" -e "$emdash" \
        -e "$times")"
    if [ -n "$code_out" ]; then
      err "Non-standard characters found in new/changed source lines (*.gd, *.sh):"
      err "(use straight quotes, ASCII hyphens '-' or '--', and 'x'/'*' instead of U+00D7):"
      printf '%s\n' "$code_out" >&2
      return 1
    fi
  fi

  info "Docs and new source lines are free of curly quotes / en-em dashes / multiplication signs (verified against tools/ci/banned_chars.json)."
}

check_comments() {
  # Flag NEW issue/PR-number citations (#123) introduced by ADDED lines in this
  # diff's GDScript comments -- CLAUDE.md's "Comments: no issue-number
  # references" rule under "Code conventions". Scoped to the diff against a base
  # ref, not a whole-tree grep of every tracked *.gd file: a repo-wide scan fails
  # on every pre-existing citation -- including ones that predate this check
  # itself -- in files this change never touched, which would fail forever
  # rather than catching only what's actually new. TODO(#N):/FIXME(#N): are
  # explicitly allowed by that rule (they link outstanding work, not explain the
  # code).
  #
  # Matching is intentionally narrow, same as before rescoping: a citation is a
  # '#' immediately followed by 2-4 digits and a word boundary -- misses
  # single-digit hashes (rank/slot markers like "#5") and never fires on a hex
  # colour literal (Color("#3355ff") has letters; a purely-numeric 6/8-digit one
  # like "#000000" fails the word-boundary check, since more digits immediately
  # follow the 4-digit match attempt).
  local base
  if ! base="$(resolve_comments_base)"; then
    warn "No base ref to diff against (shallow checkout, no 'main'/'origin/main',"
    warn "or a brand-new branch with no shared history) -- skipping the"
    warn "comment-citation check rather than scanning the whole tree."
    warn "Set SPARTA_CHECK_COMMENTS_BASE, or fetch full history (git fetch --unshallow)."
    set_result comments skip
    return 0
  fi

  local merge_base head
  merge_base="$(cd "$PROJECT_ROOT" && git merge-base HEAD "$base" 2>/dev/null)"
  head="$(cd "$PROJECT_ROOT" && git rev-parse HEAD 2>/dev/null)"
  if [ -z "$merge_base" ]; then
    warn "No common history with '$base' -- skipping the comment-citation check."
    set_result comments skip
    return 0
  fi
  if [ "$merge_base" = "$head" ]; then
    info "HEAD is '$base' (or an ancestor of it) -- no new commits to check."
    return 0
  fi

  local diff
  diff="$(cd "$PROJECT_ROOT" && git diff --no-color -U0 "$merge_base" HEAD -- '*.gd')"
  if [ -z "$diff" ]; then
    info "No GDScript changes in this diff."
    return 0
  fi

  # Turn the unified diff into "file:line:content" rows for each ADDED line
  # only (tracking the current file from "+++ b/<path>" headers and the
  # current line number from "@@ ... +<start>,<count> @@" hunk headers), so the
  # citation regex below only ever sees lines this diff actually introduces.
  local out
  out="$(printf '%s\n' "$diff" | awk '
      /^\+\+\+ / { file = substr($0, 7); next }
      /^@@ /     { match($0, /\+[0-9]+/); line = substr($0, RSTART + 1, RLENGTH - 1) + 0; next }
      /^\+/      { print file ":" line ":" substr($0, 2); line++; next }
      { next }
    ' | grep -E '#[0-9]{2,4}\b' | grep -vE '(TODO|FIXME)\(#[0-9]+\):')"

  if [ -n "$out" ]; then
    err "Issue/PR-number citations found in new/changed GDScript comment lines"
    err "(CLAUDE.md: explain the change on its own terms, not by pointing at a"
    err "tracker link -- only TODO(#N):/FIXME(#N): are allowed):"
    printf '%s\n' "$out" >&2
    return 1
  fi
  info "No new issue/PR-number citations found in this diff's GDScript comments."
}

check_file_length() {
  # Cap NEW scripts/*.gd files at MAX_NEW_FILE_LINES lines -- a modularity budget for
  # genuinely new production files (this repo has no existing CLAUDE.md rule of this shape;
  # it's a new convention this check itself introduces). Diff-scoped to files ADDED by this
  # diff (git diff --diff-filter=A), not a whole-tree scan: 167 of this repo's 274 tracked
  # *.gd files already exceed 100 lines -- several in the thousands (Unit.gd, Battle.gd, core
  # orchestration files) -- so a whole-tree gate would fail almost every PR until a large,
  # separate decomposition effort lands. Scoped to scripts/ only, not test/: this repo's
  # test-file convention deliberately groups many related test functions into one file
  # (test_soldier_melee.gd runs hundreds of lines by design), which a per-new-file budget
  # was never meant to constrain. Reuses check_comments' base resolution (and
  # SPARTA_CHECK_COMMENTS_BASE override) so local and CI agree.
  local base
  if ! base="$(resolve_comments_base)"; then
    warn "No base ref to diff against (shallow checkout, no 'main'/'origin/main',"
    warn "or a brand-new branch with no shared history) -- skipping the"
    warn "file-length check rather than scanning the whole tree."
    warn "Set SPARTA_CHECK_COMMENTS_BASE, or fetch full history (git fetch --unshallow)."
    set_result file_length skip
    return 0
  fi

  local merge_base head
  merge_base="$(cd "$PROJECT_ROOT" && git merge-base HEAD "$base" 2>/dev/null)"
  head="$(cd "$PROJECT_ROOT" && git rev-parse HEAD 2>/dev/null)"
  if [ -z "$merge_base" ]; then
    warn "No common history with '$base' -- skipping the file-length check."
    set_result file_length skip
    return 0
  fi
  if [ "$merge_base" = "$head" ]; then
    info "HEAD is '$base' (or an ancestor of it) -- no new commits to check."
    return 0
  fi

  local files=()
  while IFS= read -r -d '' f; do
    files+=("$f")
  done < <(cd "$PROJECT_ROOT" && git diff --no-color --diff-filter=A -z --name-only "$merge_base" HEAD -- 'scripts/*.gd')
  if [ ${#files[@]} -eq 0 ]; then
    info "No new scripts/*.gd files in this diff."
    return 0
  fi

  local max="${SPARTA_CHECK_MAX_NEW_FILE_LINES:-100}"
  local failed=0 f lines
  for f in "${files[@]}"; do
    lines="$(wc -l < "$PROJECT_ROOT/$f" | tr -d ' ')"
    if [ "$lines" -gt "$max" ]; then
      err "$f: $lines lines (new files are capped at $max -- see tools/README.md's file_length entry; split it up)"
      failed=1
    fi
  done
  if [ "$failed" -eq 1 ]; then
    return 1
  fi
  info "Every new scripts/*.gd file in this diff is within the ${max}-line cap."
}

check_units() {
  # Units-convention lint (docs/units-convention.md): sim geometry is authored
  # in metres and stored in world units, converted ONLY inside const
  # initializers or the few allowlisted boundary files. Diff-scoped like
  # check_comments -- fires only on lines this change ADDS, never legacy code,
  # so a repo-wide backlog cannot fail it. Reuses the same base resolution (and
  # SPARTA_CHECK_COMMENTS_BASE override) so local and CI agree.
  #
  # Three rules on added *.gd lines:
  #  1. FAIL  -- multiplying by WU_PER_M / WORLD_UNITS_PER_METER anywhere but a
  #     const initializer, outside the allowlisted boundary files: a stray
  #     runtime conversion is either a hot-loop cost or a unit-mixing bug.
  #  2. FAIL  -- the legacy "bare wu literal + metric comment" style
  #     (e.g. `= 9.0  # 0.45 m`): promote the comment to a metric expression
  #     (`0.45 * WorldScaleRef.WU_PER_M`) or mark the value `# tuned in wu`.
  #  3. WARN  -- a new length/speed-named const with a bare literal and neither
  #     a WU_PER_M expression nor a `# tuned in wu` marker. Warning-level only:
  #     the name heuristic has false positives, so it nudges review rather than
  #     gating.
  local base
  if ! base="$(resolve_comments_base)"; then
    warn "No base ref to diff against -- skipping the units-convention check."
    warn "Set SPARTA_CHECK_COMMENTS_BASE, or fetch full history."
    set_result units skip
    return 0
  fi

  local merge_base head
  merge_base="$(cd "$PROJECT_ROOT" && git merge-base HEAD "$base" 2>/dev/null)"
  head="$(cd "$PROJECT_ROOT" && git rev-parse HEAD 2>/dev/null)"
  if [ -z "$merge_base" ]; then
    warn "No common history with '$base' -- skipping the units-convention check."
    set_result units skip
    return 0
  fi
  if [ "$merge_base" = "$head" ]; then
    info "HEAD is '$base' (or an ancestor of it) -- no new commits to check."
    return 0
  fi

  local diff
  diff="$(cd "$PROJECT_ROOT" && git diff --no-color -U0 "$merge_base" HEAD -- "*.gd")"
  if [ -z "$diff" ]; then
    info "No GDScript changes in this diff."
    return 0
  fi

  # "file:line:content" rows for ADDED lines only (same awk as check_comments).
  local added
  added="$(printf '%s\n' "$diff" | awk '
      /^\+\+\+ / { file = substr($0, 7); next }
      /^@@ /     { match($0, /\+[0-9]+/); line = substr($0, RSTART + 1, RLENGTH - 1) + 0; next }
      /^\+/      { print file ":" line ":" substr($0, 2); line++; next }
      { next }
    ')"

  # Boundary files where runtime use of the scale constant is the whole point.
  # (Battle.gd is allowlisted file-level for its spawn/loadout conversion; the
  # lint pins boundary topology, review pins placement within the file.)
  local allow='^(scripts/(WorldScale|Battle|DistanceLegend)\.gd|test/)'

  # The stray-conversion rule must judge CODE, not prose: a trailing comment
  # that merely mentions the constant ("do not scale by * WU_PER_M") is a
  # legitimate -- even encouraged -- thing to write. Strip everything from the
  # first '#' in the content portion before matching. (A '#' inside a GDScript
  # string literal would be over-stripped; sim code doesn't hit that in
  # practice, and over-stripping only makes the rule more lenient.)
  local code_only
  code_only="$(printf '%s\n' "$added" | sed 's/#.*$//')"

  local stray
  stray="$(printf '%s\n' "$code_only" \
    | grep -E '\*\s*(WorldScaleRef\.WU_PER_M|WorldScale\.WU_PER_M|WU_PER_M|WORLD_UNITS_PER_METER)\b|(WU_PER_M|WORLD_UNITS_PER_METER)\s*\*' \
    | grep -vE "$allow" \
    | grep -vE '^[^:]+:[0-9]+:\s*const\s')"
  if [ -n "$stray" ]; then
    err "Runtime metric->world conversion outside the allowed boundaries"
    err "(docs/units-convention.md: conversions live in const initializers, or in"
    err "WorldScale.gd / Battle.gd loadout spawn / DistanceLegend.gd / test/):"
    printf '%s\n' "$stray" >&2
    return 1
  fi

  # Tightly anchored to the documented legacy style (`9.0  # 0.45 m`): the
  # comment must consist of exactly a metric figure and end there, so prose
  # that merely mentions a metric quantity ("spans the 80 m x 50 m field")
  # next to an unrelated float never gates the build.
  local legacy
  legacy="$(printf '%s\n' "$added" \
    | grep -E ':?=\s*-?[0-9]+\.[0-9]+\s*#\s*~?[0-9][0-9.]*\s*m(/s2?)?\s*$' \
    | grep -vE 'WU_PER_M|WORLD_UNITS_PER_METER|# tuned in wu')"
  if [ -n "$legacy" ]; then
    err "Bare world-unit literal documented by a metric comment (the pre-migration"
    err "style). Promote the comment to the value: <metres> * WorldScaleRef.WU_PER_M"
    err "-- or mark a deliberately unit-tuned knob with '# tuned in wu':"
    printf '%s\n' "$legacy" >&2
    return 1
  fi

  local nudge
  nudge="$(printf '%s\n' "$added" \
    | grep -E 'const\s+[A-Z0-9_]*(_RADIUS|_RANGE|_DIST|_DISTANCE|_SPACING|_SPEED)[A-Z0-9_]*(\s*:\s*float)?\s*:?=\s*-?[0-9]' \
    | grep -vE 'WU_PER_M|WORLD_UNITS_PER_METER|# tuned in wu')"
  if [ -n "$nudge" ]; then
    warn "New length/speed-named const(s) with a bare literal -- consider authoring"
    warn "in metres (<metres> * WorldScaleRef.WU_PER_M) or marking '# tuned in wu'"
    warn "(review nudge only, not a failure):"
    printf '%s\n' "$nudge" >&2
  fi
  info "No units-convention violations in this diff's added GDScript lines."
}

check_lint() {
  # GDScript style lint via gdtoolkit's gdlint. Config lives in .gdlintrc at the project root
  # (gdlint auto-discovers it by walking up from cwd -- no --gdlintrc flag needed as long as
  # this runs from inside the repo tree). Whole tracked *.gd tree, not diff-scoped: unlike
  # comments/units (which scan only added lines because pre-existing violations are common
  # and unrelated to any one diff), this repo's gdlint baseline is clean -- see .gdlintrc's
  # own header -- so scanning everything is both simpler and correct: any finding is new.
  if ! have gdlint; then
    warn "gdlint not installed — skipping GDScript lint."
    warn "Install it: pip install gdtoolkit==4.5.0"
    set_result lint skip
    return 0
  fi
  local files=()
  while IFS= read -r -d '' f; do
    files+=("$f")
  done < <(cd "$PROJECT_ROOT" && git ls-files -z '*.gd' -- ':!:addons')
  if [ ${#files[@]} -eq 0 ]; then
    info "No GDScript files to check."
    return 0
  fi
  ( cd "$PROJECT_ROOT" && gdlint "${files[@]}" )
}

check_own_links() {
  # lychee.toml excludes the repo's own github.com blob/tree/main links (github.com
  # answers the runner's burst with intermittent 503s); this is where they are still
  # verified, against the tracked tree and offline.
  ( cd "$PROJECT_ROOT" && bash tools/ci/check-own-blob-links.sh )
}

check_links() {
  if ! have lychee; then
    warn "lychee not installed — skipping link check."
    warn "Install it from https://github.com/lycheeverse/lychee, then re-run."
    set_result links skip
    return 0
  fi
  # Null-delimited so filenames with spaces survive into lychee's argv. Note this
  # is a bare lychee run; the CI workflow delegates to Morrison-Lab/gha's reusable
  # check-links.yml, which may carry its own ignore-list/timeout config, so a
  # local pass here doesn't guarantee an identical CI result.
  local files=()
  while IFS= read -r -d '' f; do
    files+=("$f")
  done < <(cd "$PROJECT_ROOT" && git ls-files -z '*.md')
  if [ ${#files[@]} -eq 0 ]; then
    info "No Markdown files to check."
    return 0
  fi
  ( cd "$PROJECT_ROOT" && lychee --no-progress "${files[@]}" )
}

# Set by main when `markdown` is named on the command line, so check_markdown runs
# even when this diff touches no Markdown (it only auto-skips as part of the
# default set).
MARKDOWN_REQUESTED=""

# The gha files check_markdown runs, as paths in gha, with the check-common helpers
# they import from the directory beside their own; each set is fetched into its own
# cache directory.
GHA_MARKDOWN_FILES=(lint-markdown/_pathspec.mjs lint-markdown/check_list_item_splices.mjs
  lint-markdown/check_table_splits.mjs check-common/annotations.mjs)
GHA_LINE_BREAK_FILES=(check-new-line-breaks/check-new-line-breaks.py
  check-common/diffscope.py check-common/spelling.py)

# Windows' MAX_PATH: a full path this long or longer is unreadable to an API that
# does not opt into long paths, as the line-break checker's Python does not. The
# default for SPARTA_CHECK_WINDOWS_MAX_PATH (0 disables the guard).
WINDOWS_MAX_PATH=260

# gha_cache_complete <dir> <file>... -- true when <dir> holds every named file,
# each non-empty. The one completeness test both the fetch and the offline
# fallback use, so a half-written directory never counts as a cache hit.
gha_cache_complete() {
  local dir="$1" f
  shift
  for f in "$@"; do
    [ -s "$dir/$f" ] || return 1
  done
  return 0
}

# fetch_gha_checkers <name> <path>... -- print a directory holding the named files
# from Morrison-Lab/gha, at the same paths as in gha, so that one script can import
# another from the directory beside it. They come from SPARTA_CHECK_GHA_REF (default
# v3, the tag lint-markdown.yml and check-new-line-breaks.yml pin) and are fetched on
# first use into a cache of that <name>. The cache is keyed by the commit the tag resolves to, so a moved tag fetches
# the new scripts instead of reusing stale ones. A ref gha does not have is an
# error; only a failed lookup (offline) falls back to the newest complete cached
# copy. Its progress and warnings go to stderr, since stdout is the directory the
# caller captures.
fetch_gha_checkers() {
  local name="$1"
  shift
  local ref="${SPARTA_CHECK_GHA_REF:-v3}"
  local cache_root="$PROJECT_ROOT/.check-cache/gha-$name"
  local listing ls_err ls_rc
  ls_err="$(mktemp)"
  listing="$(git ls-remote https://github.com/Morrison-Lab/gha \
      "refs/tags/$ref" "refs/tags/$ref^{}" "refs/heads/$ref" 2>"$ls_err")"
  ls_rc=$?
  if [ "$ls_rc" -ne 0 ]; then
    warn "git ls-remote could not reach Morrison-Lab/gha (exit $ls_rc):" >&2
    sed 's/^/  /' "$ls_err" >&2
    rm -f "$ls_err"
    # Newest complete cache entry; staging directories (*.tmp.*) never qualify.
    local entry
    while IFS= read -r entry; do
      case "$entry" in *.tmp.*) continue ;; esac
      if gha_cache_complete "$cache_root/$entry" "$@"; then
        warn "Using cached checkers $entry instead." >&2
        printf '%s' "$cache_root/$entry"
        return 0
      fi
    done < <(ls -1t "$cache_root" 2>/dev/null)
    err "No complete cached checkers under $cache_root to fall back on."
    return 1
  fi
  rm -f "$ls_err"
  local sha="" line
  while IFS= read -r line; do
    # An annotated tag lists its peeled commit as a second, ^{} line; prefer it.
    case "$line" in
      *"refs/tags/$ref^{}") sha="${line%%[[:space:]]*}" ;;
      *"refs/tags/$ref"|*"refs/heads/$ref") [ -n "$sha" ] || sha="${line%%[[:space:]]*}" ;;
    esac
  done <<< "$listing"
  if [ -z "$sha" ]; then
    err "Morrison-Lab/gha has no tag or branch '$ref' (check SPARTA_CHECK_GHA_REF)."
    return 1
  fi
  local dir="$cache_root/$sha"
  if ! gha_cache_complete "$dir" "$@"; then
    info "Fetching gha $name checkers at $ref ($sha)..." >&2
    local staging="$dir.tmp.$$" f
    rm -rf "$staging"
    mkdir -p "$staging"
    for f in "$@"; do
      mkdir -p "$staging/$(dirname "$f")"
      if ! curl -fsSL "https://raw.githubusercontent.com/Morrison-Lab/gha/$sha/$f" \
          -o "$staging/$f"; then
        err "Failed to download $f from Morrison-Lab/gha@$sha."
        rm -rf "$staging"
        return 1
      fi
    done
    # Never delete a complete directory another run may be reading from: if one
    # appeared while this run was downloading, keep it and drop this copy. Only an
    # incomplete leftover is replaced.
    if gha_cache_complete "$dir" "$@"; then
      rm -rf "$staging"
    else
      rm -rf "$dir"
      if ! mv "$staging" "$dir" && ! gha_cache_complete "$dir" "$@"; then
        err "Could not install the fetched checkers into $dir."
        rm -rf "$staging"
        return 1
      fi
      rm -rf "$staging"
    fi
  fi
  printf '%s' "$dir"
}

check_markdown() {
  # The BLOCKING Markdown checks CI runs from Morrison-Lab/gha:
  #   - list-item merge splices, on lines ADDED since the base (diff-scoped, as in CI);
  #   - blank lines splitting a GFM table, over the whole tracked tree (as in CI);
  #     both from lint-markdown.yml, which keeps markdownlint itself advisory;
  #   - missing semantic line breaks on the same added lines (check-new-line-breaks.yml),
  #     and on those of the website's *.qmd pages.
  # The first two are Node scripts and the third a Python one, all fetched from gha
  # rather than vendored so they stay identical to what CI runs. In the default set
  # this skips unless the diff touches *.md or *.qmd; name it explicitly to run it regardless.
  # Only the table check needs no base, so without one an explicit run checks just
  # that. Each runtime is optional on its own: a missing one skips only its checks.
  local have_node=1 have_python=1
  have node || have_node=0
  have python3 || have_python=0
  if [ "$have_node" -eq 0 ] && [ "$have_python" -eq 0 ]; then
    warn "node and python3 not installed -- skipping the Markdown checks (CI still runs them)."
    set_result markdown skip
    return 0
  fi
  local base=""
  if ! base="$(resolve_comments_base)"; then
    base=""
    if [ -z "$MARKDOWN_REQUESTED" ]; then
      warn "No base ref to diff against (shallow checkout, no 'main'/'origin/main') -- skipping."
      warn "Set SPARTA_CHECK_COMMENTS_BASE, or fetch full history (git fetch --unshallow)."
      set_result markdown skip
      return 0
    fi
  fi
  # A base that resolves can still share no history with HEAD (a shallow checkout
  # whose graft cuts it off), and `git diff base...HEAD` then fails with nothing on
  # stdout -- which the change gate below would misread as "no Markdown changed".
  # Find the merge-base explicitly, as the other diff-scoped checks do, and treat
  # none the same as no base at all.
  local merge_base=""
  if [ -n "$base" ]; then
    merge_base="$(cd "$PROJECT_ROOT" && git merge-base HEAD "$base" 2>/dev/null)" || true
    if [ -z "$merge_base" ]; then
      warn "No common history with '$base' (shallow checkout?)."
      base=""
      if [ -z "$MARKDOWN_REQUESTED" ]; then
        warn "Skipping; fetch full history (git fetch --unshallow) or run 'tools/check.sh markdown'."
        set_result markdown skip
        return 0
      fi
    fi
  fi
  if [ -z "$MARKDOWN_REQUESTED" ]; then
    local changed
    changed="$(cd "$PROJECT_ROOT" && git diff --name-only "$merge_base" HEAD -- '*.md' '*.qmd')"
    if [ -z "$changed" ]; then
      info "No committed Markdown changes since $base -- skipping (run 'tools/check.sh markdown' to force)."
      set_result markdown skip
      return 0
    fi
  fi
  # A checker that could not run, for want of its runtime or of a diff base, makes
  # the result `skip`, not `pass`: a pass has to mean every blocking check ran and
  # passed.
  local failed=0 incomplete=0
  if [ "$have_node" -eq 1 ]; then
    check_markdown_node "$base" || failed=1
  else
    warn "node not installed -- skipping the list-item splice and table-split checks."
    incomplete=1
  fi
  if [ "$have_python" -eq 0 ]; then
    warn "python3 not installed -- skipping the semantic line-break check."
    incomplete=1
  elif [ -z "$merge_base" ]; then
    warn "No base ref to diff against -- skipping the diff-scoped semantic line-break check."
    incomplete=1
  else
    check_markdown_line_breaks "$merge_base" || failed=1
  fi
  if [ "$failed" -ne 0 ]; then
    set_result markdown fail
    return 1
  fi
  if [ "$incomplete" -ne 0 ]; then
    warn "Not every Markdown check ran -- reporting skip (CI still runs them all)."
    set_result markdown skip
  fi
  return 0
}

# check_markdown_node <base> -- lint-markdown.yml's two blocking checks: list-item
# splices on lines added since <base> (skipped when <base> is empty) and table splits
# over the whole tracked tree. Returns non-zero when either fails or the checkers
# cannot be fetched.
check_markdown_node() {
  local base="$1" dir failed=0
  if ! dir="$(fetch_gha_checkers lint-markdown "${GHA_MARKDOWN_FILES[@]}")"; then
    return 1
  fi
  # A native Windows node can't open a Git Bash /c/... path; hand it C:/... instead.
  if have cygpath; then
    dir="$(cygpath -m "$dir")"
  fi
  if [ -n "$base" ]; then
    info "List-item merge splices on lines added since $base:"
    if ! ( cd "$PROJECT_ROOT" && MARKDOWNLINT_GLOBS='*.md' LIST_ITEM_SPLICE_BASE_REF="$base" \
        LIST_ITEM_SPLICE_FAIL=true node "$dir/lint-markdown/check_list_item_splices.mjs" ); then
      failed=1
    fi
  else
    warn "No base ref to diff against -- skipping the diff-scoped list-item splice check."
    warn "Set SPARTA_CHECK_COMMENTS_BASE, or fetch full history (git fetch --unshallow)."
  fi
  info "Blank lines splitting a table, whole tracked tree:"
  if ! ( cd "$PROJECT_ROOT" && MARKDOWNLINT_GLOBS='*.md' TABLE_SPLIT_FAIL=true \
      node "$dir/lint-markdown/check_table_splits.mjs" ); then
    failed=1
  fi
  return "$failed"
}

# check_markdown_line_breaks <merge-base> -- check-new-line-breaks.yml's check on the
# lines added since <merge-base> to Markdown files and the website's *.qmd pages. The
# NLB_* inputs mirror CI's: NLB_GLOBS is the caller's `globs`, and the rest are the
# reusable workflow's defaults, which the caller leaves alone. NLB_SCOPE is
# left at the checker's own default, as in CI: on a clean tree it reads the
# committed lines, and on a dirty one the working tree, which keeps line numbers and
# line text in step (pinning committed scope on a dirty tree reads one from HEAD and
# the other from the working tree).
check_markdown_line_breaks() {
  local merge_base="$1" dir
  if ! dir="$(fetch_gha_checkers check-new-line-breaks "${GHA_LINE_BREAK_FILES[@]}")"; then
    return 1
  fi
  if have cygpath; then
    dir="$(cygpath -m "$dir")"
  fi
  # On Windows a file path at or past MAX_PATH makes the checker's is_file() read
  # return False, so it silently skips the file and can report a clean pass. Refuse
  # to run rather than trust that pass. The list is the working tree against the
  # merge-base, a superset of what the checker reads in either scope; only files that
  # still exist are read, so deletions are filtered out; NUL-delimited names keep
  # non-ASCII paths unquoted.
  local max_path="${SPARTA_CHECK_WINDOWS_MAX_PATH:-$WINDOWS_MAX_PATH}"
  case "$max_path" in
    ''|*[!0-9]*)
      err "SPARTA_CHECK_WINDOWS_MAX_PATH must be a non-negative integer, got '$max_path'."
      return 1 ;;
  esac
  if have cygpath && [ "$max_path" -gt 0 ]; then
    local names f win
    names="$(mktemp)"
    if ! ( cd "$PROJECT_ROOT" && git diff -z --name-only --diff-filter=d "$merge_base" -- '*.md' '*.qmd' ) > "$names"; then
      err "Could not list the Markdown files changed since $merge_base."
      rm -f "$names"
      return 1
    fi
    while IFS= read -r -d '' f; do
      win="$(cygpath -w "$PROJECT_ROOT/$f")"
      if [ "${#win}" -ge "$max_path" ]; then
        err "$f is ${#win} characters as a Windows path, past the $max_path limit;"
        err "the line-break checker would skip it unread. Run from a shorter checkout path,"
        err "or set SPARTA_CHECK_WINDOWS_MAX_PATH=0 if Windows long paths are enabled."
        rm -f "$names"
        return 1
      fi
    done < "$names"
    rm -f "$names"
  fi
  info "Missing semantic line breaks on lines added since $merge_base:"
  # PYTHONUTF8 keeps a Windows Python from decoding the Markdown as cp1252.
  ( cd "$PROJECT_ROOT" && PYTHONUTF8=1 NLB_BASE_REF="$merge_base" NLB_GLOBS='*.md *.qmd' \
      NLB_PATHS_IGNORE='' NLB_FAIL=true NLB_CLAUSE_BREAKS=true NLB_CLAUSE_MIN_LENGTH=80 \
      python3 "$dir/check-new-line-breaks/check-new-line-breaks.py" )
}

# --- driver ----------------------------------------------------------------

check_shell_tests() {
  # Self-contained unit tests for tools/lib's shell helpers: every
  # tools/lib/tests/test-*.sh, run with bash and aggregated. No Godot, no diff-scoping
  # -- each test file owns its own fixtures (see e.g.
  # tools/lib/tests/test-demo-defect-metrics.sh) and asserts against them directly, so
  # this driver only runs them and reports which ones failed.
  local dir="$PROJECT_ROOT/tools/lib/tests"
  local files=()
  if [ -d "$dir" ]; then
    # Newline-delimited, not null-delimited + `sort -z` -- `sort -z` is a GNU
    # extension absent from the BSD sort macOS ships, and test file names never
    # contain whitespace, so the null-safety a -print0/-z pipeline buys elsewhere
    # in this script isn't needed here.
    while IFS= read -r f; do
      files+=("$f")
    done < <(find "$dir" -maxdepth 1 -name 'test-*.sh' -print | sort)
  fi
  if [ ${#files[@]} -eq 0 ]; then
    info "No shell tests in tools/lib/tests -- nothing to run."
    set_result shell_tests skip
    return 0
  fi
  local failed=0 f
  for f in "${files[@]}"; do
    info "Running $(basename "$f")"
    if ! bash "$f"; then
      err "FAILED: $f"
      failed=1
    fi
  done
  if [ "$failed" -ne 0 ]; then
    set_result shell_tests fail
    return 1
  fi
  return 0
}

check_demo_defects() {
  # Deterministic demo defect scan, diff-scoped like check_units so legacy demos never
  # fail it. Two independent passes over this change's demo-declaration files:
  #
  #   1. Every scripted-input demo (demos/inputs/*.json) this change adds or edits gets
  #      a FULL state dump and a DemoDefects verdict pass -- the formation defect
  #      metrics plus the script's own declared expectations, exit-code gated (see
  #      tools/demo/analyze_transcript.gd). Each changed script drives a real headless
  #      battle, so budget a few seconds to a minute apiece.
  #   2. Every changed replay sidecar (demos/*.defects.json -- see demos/README.md's
  #      "Sidecar declarations" section) gets its shape validated (`expect` absent or
  #      an array, `defect_exemptions` absent or an object): a shape failure fails the
  #      check exactly like a malformed input script does, since it silently disables
  #      every metric for the clip. When this tree also carries
  #      tools/demo/DemoStateSink.gd (the replay-side FULL-dump support), the sidecar's
  #      paired replay (demos/<name>.json) additionally gets the same dump-and-analyze
  #      pass as an input script. On a tree without DemoStateSink.gd, the sidecar is
  #      shape-validated locally only; the analyzer pass for a replay sidecar runs in
  #      CI's sweep instead.
  #
  # Ordering: the jq check, the base resolution, the diff scoping, and the "nothing
  # to scan" skip all run before require_godot, and so does the sidecar shape
  # validation itself (jq-only) -- a machine with no Godot install still gets a
  # useful verdict on an empty diff or a malformed sidecar, and never fails this
  # check for a missing binary it doesn't need. require_godot is only called once
  # something in the diff actually needs a Godot run: a changed input script
  # (always), or a changed sidecar on a tree that carries the replay-dump support
  # (tools/demo/DemoStateSink.gd).
  if ! have jq; then
    warn "jq not found -- skipping the demo defect scan."
    set_result demo_defects skip
    return 0
  fi
  local base
  if ! base="$(resolve_comments_base)"; then
    warn "No base ref to diff against -- skipping the demo defect scan."
    warn "Set SPARTA_CHECK_COMMENTS_BASE, or fetch full history."
    set_result demo_defects skip
    return 0
  fi
  local changed changed_sidecars
  changed="$(cd "$PROJECT_ROOT" && git diff --no-color --name-only "$base" HEAD -- ':(glob)demos/inputs/*.json')"
  changed_sidecars="$(cd "$PROJECT_ROOT" && git diff --no-color --name-only "$base" HEAD -- ':(glob)demos/*.defects.json')"
  if [ -z "$changed" ] && [ -z "$changed_sidecars" ]; then
    info "No changed demo input scripts or replay sidecars -- nothing to scan."
    set_result demo_defects skip
    return 0
  fi
  local failed=0 script ticks dir rc

  # Sidecar shape validation is jq-only, so it runs regardless of whether Godot is
  # available or needed below.
  local has_replay_dump=0
  if [ -f "$PROJECT_ROOT/tools/demo/DemoStateSink.gd" ]; then
    has_replay_dump=1
  fi
  local sidecar
  if [ -n "$changed_sidecars" ]; then
    while IFS= read -r sidecar; do
      [ -f "$PROJECT_ROOT/$sidecar" ] || continue   # deleted in this diff
      info "Validating $sidecar"
      if ! demo_sidecar_shape_ok "$PROJECT_ROOT/$sidecar"; then
        err "Malformed sidecar $sidecar -- expect must be an array and defect_exemptions must be an object, both optional"
        failed=1
      fi
    done <<< "$changed_sidecars"
  fi

  # Nothing past this point runs without Godot: a changed input script always needs
  # a dump-and-analyze pass, and a changed sidecar needs one too when this tree has
  # the replay-dump support. A tree without that support, scanning only sidecars,
  # is done -- it already validated every shape it can locally.
  local needs_godot=0
  [ -n "$changed" ] && needs_godot=1
  if [ -n "$changed_sidecars" ] && [ "$has_replay_dump" -eq 1 ]; then
    needs_godot=1
  fi
  if [ "$needs_godot" -ne 1 ]; then
    if [ -n "$changed_sidecars" ]; then
      info "Sidecar(s) shape-validated locally; this tree has no tools/demo/DemoStateSink.gd, so the analyzer pass for a replay sidecar runs in CI's sweep instead."
    fi
    if [ "$failed" -ne 0 ]; then
      set_result demo_defects fail
      return 1
    fi
    return 0
  fi
  require_godot || return 1

  # The here-string reads one empty line when $changed is empty; the deleted-file
  # guard below skips it harmlessly, so no separate emptiness check is needed here.
  while IFS= read -r script; do
    [ -z "$script" ] && continue
    [ -f "$PROJECT_ROOT/$script" ] || continue   # deleted in this diff
    # The scan's tick set is the script's own: its `state` defaults plus every
    # declared expectation tick (ranges contribute both ends), matching what a
    # dump run arms. A script declaring neither gets a generic early-to-mid
    # sampling so the scan still sees the battle develop.
    ticks="$(jq -r '((.state // []) + ([.expect // [] | .[] | .tick? // empty] | flatten)) | map(tonumber? // empty) | unique | map(tostring) | join(",")' "$PROJECT_ROOT/$script" 2>/dev/null || true)"
    [ -z "$ticks" ] && ticks="8,60,120,180,240,300"
    dir="$(mktemp -d "${TMPDIR:-/tmp}/sparta-check.XXXXXX")"
    info "Scanning $script at ticks $ticks"
    # Same grading as the CI step: a failed dump and an unusable-input analyzer exit
    # (rc 2) WARN rather than fail -- absence of data is not a defect -- and only a
    # genuine defect verdict (rc 1) fails, so local and CI verdicts stay in sync.
    if ! SPARTA_DEMO_STATE_FULL=1 \
         "$PROJECT_ROOT/tools/demo/dump-state.sh" "$script" "$ticks" "$dir" >/dev/null 2>&1; then
      warn "State dump failed for $script -- skipping its scan (CI warns the same way)."
      rm -rf "$dir"
      continue
    fi
    # The script always goes in: it carries both the declared `expect` assertions
    # and any `defect_exemptions`, and the analyzer treats either as optional.
    rc=0
    "$GODOT_BIN" --headless --path "$PROJECT_ROOT" -s tools/demo/analyze_transcript.gd -- \
      "$dir" --script "$PROJECT_ROOT/$script" || rc=$?
    if [ "$rc" -eq 1 ]; then
      err "Defect scan failed for $script"
      failed=1
    elif [ "$rc" -eq 3 ]; then
      # The script's own declarations are malformed, so NOTHING was judged for this
      # clip. Gate on it: a silent skip here loses every metric behind a green check.
      err "Malformed expect/defect_exemptions block in $script -- nothing was scanned"
      failed=1
    elif [ "$rc" -ne 0 ]; then
      warn "Defect scan input unusable for $script (rc=$rc); nothing gated."
    fi
    rm -rf "$dir"
  done <<< "$changed"

  if [ -n "$changed_sidecars" ] && [ "$has_replay_dump" -eq 1 ]; then
    local replay
    # DemoRunner.gd references the DemoStateSink class_name global, which only an
    # --import pass registers on a cold checkout -- the same reason
    # tools/demo/dump-state.sh and website/tools/dump-demo-states.sh both import
    # before driving a scene. Do it once, up front, rather than letting a cold
    # tree's failure get swallowed into the "State dump failed" warn below, which
    # would silently no-op this whole pass.
    ensure_project_imported || return 1
    while IFS= read -r sidecar; do
      [ -f "$PROJECT_ROOT/$sidecar" ] || continue   # deleted in this diff
      # Already shape-validated above; a sidecar that failed there is already
      # counted in $failed and gets no further pass here.
      demo_sidecar_shape_ok "$PROJECT_ROOT/$sidecar" || continue
      replay="${sidecar%.defects.json}.json"
      if [ ! -f "$PROJECT_ROOT/$replay" ]; then
        warn "No paired replay $replay for $sidecar -- skipping its analyzer pass (CI's catalog sweep will report it instead)."
        continue
      fi
      ticks="$(jq -r '((.state // []) + ([.expect // [] | .[] | .tick? // empty] | flatten)) | map(tonumber? // empty) | unique | map(tostring) | join(",")' "$PROJECT_ROOT/$sidecar" 2>/dev/null || true)"
      [ -z "$ticks" ] && ticks="8,60,120,180,240,300"
      dir="$(mktemp -d "${TMPDIR:-/tmp}/sparta-check.XXXXXX")"
      info "Scanning $replay (via $sidecar) at ticks $ticks"
      rc=0
      # Its own user folder: a setting the test suite left behind must not shape the clip.
      run_in_isolated_user_dir run_bounded "$DUMP_TIMEOUT" \
        env SPARTA_DEMO_REPLAY="res://$replay" SPARTA_DEMO_STATE="$ticks" \
            SPARTA_DEMO_STATE_DIR="$dir" SPARTA_DEMO_STATE_FULL=1 \
        "$GODOT_BIN" --headless --fixed-fps 60 --path "$PROJECT_ROOT" \
          res://tools/demo/DemoRunner.tscn >/dev/null 2>&1 || rc=$?
      if run_bounded_timed_out "$rc"; then
        warn "State dump timed out after ${DUMP_TIMEOUT}s for $replay and was killed (no orphan left behind) -- skipping its scan."
        rm -rf "$dir"
        continue
      fi
      if [ "$rc" -ne 0 ]; then
        warn "State dump failed for $replay -- skipping its scan (CI warns the same way)."
        rm -rf "$dir"
        continue
      fi
      rc=0
      "$GODOT_BIN" --headless --path "$PROJECT_ROOT" -s tools/demo/analyze_transcript.gd -- \
        "$dir" --script "$PROJECT_ROOT/$sidecar" || rc=$?
      if [ "$rc" -eq 1 ]; then
        err "Defect scan failed for $replay (sidecar $sidecar)"
        failed=1
      elif [ "$rc" -eq 3 ]; then
        err "Malformed expect/defect_exemptions block in $sidecar -- nothing was scanned"
        failed=1
      elif [ "$rc" -ne 0 ]; then
        warn "Defect scan input unusable for $replay (rc=$rc); nothing gated."
      fi
      rm -rf "$dir"
    done <<< "$changed_sidecars"
  fi

  if [ "$failed" -ne 0 ]; then
    set_result demo_defects fail
    return 1
  fi
  return 0
}

run_check() {
  local name="$1"
  section "$name"
  local fn="check_${name}"
  if ! declare -F "$fn" >/dev/null; then
    err "Unknown check: $name (try --list)"
    set_result "$name" fail
    return 1
  fi
  if "$fn"; then
    # A check may have set its own result (e.g. 'skip'); default to pass.
    if [ -z "$(get_result "$name")" ]; then
      set_result "$name" pass
    fi
  else
    set_result "$name" fail
  fi
}

# Say under the summary what this run did not look at: uncommitted edits, and, for a list of
# checks given by hand ($1 non-empty), any default check or lint that the diff calls for.
scope_notes() {
  local by_hand="$1" base merge_base
  shift
  note_uncommitted_edits "$PROJECT_ROOT" "$@"
  [ -n "$by_hand" ] || return 0
  base="$(resolve_comments_base)" || return 0
  merge_base="$(git -C "$PROJECT_ROOT" merge-base HEAD "$base" 2>/dev/null)" || return 0
  note_omitted_checks "$PROJECT_ROOT" "$merge_base" "${DEFAULT_CHECKS[*]} lint" "$@"
}

main() {
  local checks=() by_hand=1
  for arg in "$@"; do
    case "$arg" in
      -h|--help) usage; exit 0 ;;
      -l|--list) list_checks; exit 0 ;;
      all)       checks+=("${ALL_CHECKS[@]}") ;;
      markdown)  checks+=("$arg"); MARKDOWN_REQUESTED=1 ;;
      validate|test|chars|comments|units|file_length|shell_tests|own_links|coverage|patch_coverage|lint|links|demo_defects) checks+=("$arg") ;;
      *) err "Unknown argument: $arg"; usage; exit 2 ;;
    esac
  done
  if [ ${#checks[@]} -eq 0 ]; then
    checks=("${DEFAULT_CHECKS[@]}")
    by_hand=""
  fi

  # De-duplicate (order-preserving) so e.g. `all validate` or repeated names run
  # each check once and print one summary line apiece.
  local deduped=() c seen name
  for c in "${checks[@]}"; do
    seen=""
    if [ ${#deduped[@]} -gt 0 ]; then
      for name in "${deduped[@]}"; do
        if [ "$name" = "$c" ]; then seen=1; break; fi
      done
    fi
    [ -z "$seen" ] && deduped+=("$c")
  done
  checks=("${deduped[@]}")

  # If both a plain `test` and a coverage-shaped check (`coverage`/`patch_coverage`)
  # were requested in this same invocation, run the coverage-shaped one FIRST --
  # check_test's own short-circuit (see its comment) only has something to reuse if
  # a coverage-shaped check already ran and recorded a result, and `test` sorts
  # before both in DEFAULT_CHECKS/ALL_CHECKS, so without this reorder it would
  # always run first and the short-circuit would never fire for `all` or any
  # explicit `test coverage`/`test patch_coverage` combination. Reinserts `test`
  # immediately after the first coverage-shaped check found, preserving every
  # other check's relative order.
  local has_test="" has_cov_shaped=""
  for c in "${checks[@]}"; do
    [ "$c" = "test" ] && has_test=1
    { [ "$c" = "coverage" ] || [ "$c" = "patch_coverage" ]; } && has_cov_shaped=1
  done
  if [ -n "$has_test" ] && [ -n "$has_cov_shaped" ]; then
    local reordered=() inserted=""
    for c in "${checks[@]}"; do
      [ "$c" = "test" ] && continue
      reordered+=("$c")
      if [ -z "$inserted" ] && { [ "$c" = "coverage" ] || [ "$c" = "patch_coverage" ]; }; then
        reordered+=("test")
        inserted=1
      fi
    done
    checks=("${reordered[@]}")
  fi

  preflight_godot_count

  for name in "${checks[@]}"; do
    run_check "$name" || true
  done

  # Summary.
  section "summary"
  local failed=0
  for name in "${checks[@]}"; do
    case "$(get_result "$name")" in
      pass) printf '  %sPASS%s  %s\n' "$C_GREEN" "$C_RESET" "$name" ;;
      skip) printf '  %sSKIP%s  %s\n' "$C_YELLOW" "$C_RESET" "$name" ;;
      *)    printf '  %sFAIL%s  %s\n' "$C_RED" "$C_RESET" "$name"; failed=1 ;;
    esac
  done
  scope_notes "$by_hand" "${checks[@]}"
  if [ "$failed" -ne 0 ]; then
    printf '\n%sSome checks failed.%s\n' "$C_RED$C_BOLD" "$C_RESET"
    exit 1
  fi
  printf '\n%sAll checks passed.%s\n' "$C_GREEN$C_BOLD" "$C_RESET"
}

main "$@"
