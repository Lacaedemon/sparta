#!/usr/bin/env bash
# Unit test for tools/lib/isolated-user-dir.sh: a Godot run must never touch the
# player's real user folder.
#
#   1. a fake Godot that writes settings.cfg under APPDATA and XDG_DATA_HOME leaves the
#      real folder byte for byte as it was, and the scratch folder is gone afterwards
#   2. two runs at once get different folders
#   3. an EXIT trap the script already set still runs
#   4. run_in_isolated_user_dir isolates one command, removes its folder, keeps its status
#   5. every script that launches Godot isolates its user folder
#
# No Godot, no network. Run by tools/check.sh's shell_tests check.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
LIB="$REPO_ROOT/tools/lib/isolated-user-dir.sh"
FAILURES=0

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

ok() { echo "ok: $1"; }
fail() { echo "FAIL: $1"; FAILURES=$((FAILURES + 1)); }

# The player's real folders: both variables point at one folder holding a settings.cfg.
real="$tmp/real"
mkdir -p "$real/Godot/app_userdata/Sparta" "$real/godot/app_userdata/Sparta"
printf 'form_up_dist_default=3\n' > "$real/Godot/app_userdata/Sparta/settings.cfg"
printf 'form_up_dist_default=3\n' > "$real/godot/app_userdata/Sparta/settings.cfg"
snapshot() { find "$real" -type f -exec cksum {} + | sort; }
before="$(snapshot)"

# A fake Godot: writes where the real one would save Settings, and reports its folder.
cat > "$tmp/fake-godot" <<'EOF'
#!/usr/bin/env bash
for d in "$APPDATA/Godot/app_userdata/Sparta" "$XDG_DATA_HOME/godot/app_userdata/Sparta"; do
  mkdir -p "$d"
  printf 'form_up_dist_default=0\n' > "$d/settings.cfg"
done
echo "$APPDATA"
EOF
chmod +x "$tmp/fake-godot"

# 1. isolated run
folder="$(APPDATA="$real" XDG_DATA_HOME="$real" bash -c \
  ". '$LIB'; isolate_godot_user_dir; '$tmp/fake-godot'")"
if [ "$(snapshot)" = "$before" ]; then ok "real settings.cfg untouched"
else fail "real settings.cfg changed"; fi
if [ -n "$folder" ] && [ "$folder" != "$real" ] && [ ! -e "$folder" ]; then
  ok "scratch folder removed on exit"
else fail "scratch folder '$folder' left behind or equals the real one"; fi

# 2. concurrent runs
APPDATA="$real" XDG_DATA_HOME="$real" bash -c \
  ". '$LIB'; isolate_godot_user_dir; '$tmp/fake-godot'; sleep 1" > "$tmp/a.out" &
APPDATA="$real" XDG_DATA_HOME="$real" bash -c \
  ". '$LIB'; isolate_godot_user_dir; '$tmp/fake-godot'; sleep 1" > "$tmp/b.out" &
wait
if [ -s "$tmp/a.out" ] && ! cmp -s "$tmp/a.out" "$tmp/b.out" && [ "$(snapshot)" = "$before" ]; then
  ok "concurrent runs use different folders and leave the real one alone"
else fail "concurrent runs shared a folder or touched the real one"; fi

# 3. an earlier EXIT trap survives
out="$(APPDATA="$real" XDG_DATA_HOME="$real" bash -c \
  "trap 'echo earlier-trap-ran' EXIT; . '$LIB'; isolate_godot_user_dir; '$tmp/fake-godot'")"
case "$out" in
  *earlier-trap-ran*) ok "existing EXIT trap still runs" ;;
  *) fail "existing EXIT trap was replaced" ;;
esac
last="$(printf '%s\n' "$out" | head -n1)"
if [ ! -e "$last" ]; then ok "scratch folder removed alongside the earlier trap"
else fail "scratch folder '$last' left behind when an earlier trap existed"; fi

# An earlier trap whose command holds a single quote must survive too.
out="$(APPDATA="$real" XDG_DATA_HOME="$real" bash -c \
  "trap 'echo \"it'\"'\"'s tricky\"' EXIT;. '$LIB'; isolate_godot_user_dir; '$tmp/fake-godot'")"
case "$out" in
  *"it's tricky"*) ok "earlier trap with a single quote still runs" ;;
  *) fail "earlier trap with a single quote was lost" ;;
esac
last="$(printf '%s\n' "$out" | head -n1)"
if [ ! -e "$last" ]; then ok "scratch folder removed beside a quoted earlier trap"
else fail "scratch folder '$last' left behind beside a quoted earlier trap"; fi

# An earlier trap whose own text does not parse (an odd single quote) must not stop the
# folder's removal: the old rebuilt trap string failed to parse as a whole.
folder="$(APPDATA="$real" XDG_DATA_HOME="$real" bash -c \
  "trap 'echo it'\"'\"'s tricky' EXIT; . '$LIB'; isolate_godot_user_dir; echo \"\$APPDATA\"" \
  2>/dev/null || true)"
if [ -n "$folder" ] && [ ! -e "$folder" ]; then ok "folder removed beside an unparseable earlier trap"
else fail "folder '$folder' left behind beside an unparseable earlier trap"; fi

# 4. single-command wrapper
rc=0
folder="$(APPDATA="$real" XDG_DATA_HOME="$real" bash -c \
  ". '$LIB'; run_in_isolated_user_dir '$tmp/fake-godot'")" || rc=$?
if [ "$rc" -eq 0 ] && [ "$(snapshot)" = "$before" ] && [ ! -e "$folder" ]; then
  ok "run_in_isolated_user_dir leaves the real folder alone and cleans up"
else fail "run_in_isolated_user_dir touched the real folder or left its own"; fi
rc=0
APPDATA="$real" XDG_DATA_HOME="$real" bash -c \
  ". '$LIB'; run_in_isolated_user_dir bash -c 'exit 7'" || rc=$?
if [ "$rc" -eq 7 ]; then ok "run_in_isolated_user_dir returns the command's status"
else fail "run_in_isolated_user_dir returned $rc, wanted 7"; fi

# Other tools keep their per-user files under APPDATA; the helper pins them first.
out="$(APPDATA="$real" XDG_DATA_HOME="$real" PYTHONUSERBASE='' bash -c \
  ". '$LIB'; isolate_godot_user_dir; echo \"\$PYTHONUSERBASE\"")"
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*)
    if [ "$out" = "$real/Python" ]; then ok "PYTHONUSERBASE keeps the real location"
    else fail "PYTHONUSERBASE is '$out', wanted '$real/Python'"; fi
    out="$(APPDATA="$real" XDG_DATA_HOME="$real" GH_CONFIG_DIR='' XDG_CONFIG_HOME='' bash -c \
      ". '$LIB'; isolate_godot_user_dir; echo \"\$GH_CONFIG_DIR\"")"
    if [ "$out" = "$real/GitHub CLI" ]; then ok "GH_CONFIG_DIR keeps the real location"
    else fail "GH_CONFIG_DIR is '$out', wanted '$real/GitHub CLI'"; fi ;;
esac
# Off Windows nothing is pinned, even with APPDATA set (a nested call sees the outer one's).
out="$(APPDATA="$real" XDG_DATA_HOME="$real" PYTHONUSERBASE='' GH_CONFIG_DIR='' bash -c \
  "OSTYPE=linux-gnu; . '$LIB'; isolate_godot_user_dir; echo \"[\$PYTHONUSERBASE][\$GH_CONFIG_DIR]\"")"
if [ "$out" = "[][]" ]; then ok "nothing is pinned off Windows"
else fail "pinned variables set off Windows: $out"; fi

# On macOS the folder hangs off HOME, which moves for Godot alone.
home="$tmp/home of a mac"
mac_folder="Library/Application Support/Godot/app_userdata/Sparta"
mkdir -p "$home/$mac_folder"
printf 'form_up_dist_default=3\n' > "$home/$mac_folder/settings.cfg"
cat > "$tmp/fake mac godot" <<'EOF'
#!/usr/bin/env bash
d="$HOME/Library/Application Support/Godot/app_userdata/Sparta"
mkdir -p "$d"
printf 'form_up_dist_default=0\n' > "$d/settings.cfg"
echo "$HOME|$*"
EOF
chmod +x "$tmp/fake mac godot"
home_before="$(find "$home" -type f -exec cksum {} +)"
on_a_mac() { HOME="$home" GODOT_BIN="$tmp/fake mac godot" bash -c "set -eu; OSTYPE=darwin24; . '$LIB'; $1"; }

out="$(on_a_mac 'isolate_godot_user_dir; "$GODOT_BIN" --a "b c"; echo "$HOME"')"
folder="${out%%|*}"
if [ "$folder" != "$home" ] && [ "$out" = "$folder|--a b c
$home" ]; then ok "on macOS Godot gets a HOME of its own and the script keeps its own"
else fail "on macOS the run gave: $out"; fi
if [ -n "$folder" ] && [ ! -e "$folder" ]; then ok "the folder for Godot's HOME is removed on exit"
else fail "the folder '$folder' was left behind"; fi

# A script started by another one, and a command with a folder of its own, each use theirs.
out="$(on_a_mac "isolate_godot_user_dir; \"\$GODOT_BIN\"
  bash -c \"OSTYPE=darwin24; . '$LIB'; isolate_godot_user_dir; \\\"\\\$GODOT_BIN\\\"\"
  run_in_isolated_user_dir \"\$GODOT_BIN\"")"
if [ "$(printf '%s\n' "$out" | sort -u | grep -c .)" = 3 ]; then ok "on macOS nested runs use different folders"
else fail "on macOS nested runs shared a folder: $out"; fi

out="$(on_a_mac 'run_in_isolated_user_dir "$GODOT_BIN"')"
if [ "$out" != "$home|" ]; then ok "on macOS a wrapped command gets a HOME of its own"
else fail "on macOS a wrapped command kept the real HOME"; fi
if [ "$(find "$home" -type f -exec cksum {} +)" = "$home_before" ]; then ok "on macOS the real settings.cfg is untouched"
else fail "on macOS the real settings.cfg changed"; fi

# A binary that is not there keeps its name, so the script can say which one it missed.
out="$(HOME="$home" bash -c "set -eu; OSTYPE=darwin24; GODOT_BIN=no-such-godot; . '$LIB'; isolate_godot_user_dir; echo \"\$GODOT_BIN\"")"
if [ "$out" = no-such-godot ]; then ok "on macOS a missing binary keeps its name"
else fail "on macOS a missing binary became: $out"; fi

# An earlier trap that fails under set -e must not stop the folder's removal.
folder="$(APPDATA="$real" XDG_DATA_HOME="$real" bash -c \
  "set -e; trap 'false' EXIT; . '$LIB'; isolate_godot_user_dir; echo \"\$APPDATA\"" || true)"
if [ -n "$folder" ] && [ ! -e "$folder" ]; then ok "folder removed although an earlier trap fails"
else fail "folder '$folder' left behind by a failing earlier trap"; fi

# A folder that cannot be removed must neither skip the earlier trap, change the script's
# status, nor change the status the earlier trap sees. `rm` is shadowed to fail.
# The folders such runs leave behind land in the test's own $tmp (TMPDIR below), and a
# decoy in the real temp directory must survive: the test removes nothing outside $tmp.
decoy="$(mktemp -d "${TMPDIR:-/tmp}/sparta-userdir.XXXXXX")"
for want in 0 5; do
  rc=0
  out="$(TMPDIR="$tmp" APPDATA="$real" XDG_DATA_HOME="$real" bash -c \
    "set -e; rm() { return 1; }; trap 'echo prev-saw-\$?' EXIT; . '$LIB'; isolate_godot_user_dir; \
     exit $want")" || rc=$?
  if [ "$rc" -eq "$want" ] && printf '%s\n' "$out" | grep -qx "prev-saw-$want"; then
    ok "failing removal keeps status $want and runs the earlier trap"
  else fail "failing removal: status $rc (wanted $want), output: $out"; fi
done
rc=0
TMPDIR="$tmp" APPDATA="$real" XDG_DATA_HOME="$real" bash -c \
  "set -e; rm() { return 1; }; . '$LIB'; run_in_isolated_user_dir bash -c 'exit 3' || true; \
   run_in_isolated_user_dir true" || rc=$?
if [ "$rc" -eq 0 ]; then ok "run_in_isolated_user_dir survives a failing removal"
else fail "run_in_isolated_user_dir aborted on a failing removal (rc $rc)"; fi
if [ -d "$decoy" ]; then ok "a folder outside the test's temp directory was not removed"
else fail "the test removed a folder outside its own temp directory"; fi
rmdir "$decoy"

# A folder that cannot be removed is named in one warning line on stderr, status unchanged.
for body in 'isolate_godot_user_dir; exit 4' 'run_in_isolated_user_dir true; exit 4'; do
  rc=0
  TMPDIR="$tmp" APPDATA="$real" XDG_DATA_HOME="$real" bash -c \
    "set -e; rm() { return 1; }; . '$LIB'; $body" 2> "$tmp/err.txt" || rc=$?
  if [ "$rc" -eq 4 ] && [ "$(grep -c 'could not remove' "$tmp/err.txt")" -eq 1 ] \
    && grep -q 'user folder .*sparta-userdir\.' "$tmp/err.txt"; then
    ok "a failing removal warns once, naming the folder, and keeps the status ($body)"
  else fail "failing removal warning/status wrong (rc $rc): $(cat "$tmp/err.txt")"; fi
done

# A wrapped shell function that sets globals named dir and rc must not redirect the removal
# or change the status: the function leaves rc=9 and returns 0, and dir names a decoy.
mkdir -p "$tmp/victim"
rc=0
TMPDIR="$tmp" APPDATA="$real" XDG_DATA_HOME="$real" bash -c \
  ". '$LIB'; clobber() { dir='$tmp/victim'; rc=9; return 0; }; run_in_isolated_user_dir clobber" \
  || rc=$?
if [ "$rc" -eq 0 ] && [ -d "$tmp/victim" ]; then ok "a wrapped function's globals dir and rc are harmless"
else fail "wrapped globals changed the status ($rc) or removed the decoy"; fi

# A relative TMPDIR must still give an absolute folder (Godot ignores a relative XDG_DATA_HOME),
# also when CDPATH is set, which would make cd print the folder a second time.
mkdir -p "$tmp/rel"
for cdpath in '' "$tmp:."; do
  out="$(cd "$tmp" && APPDATA="$real" XDG_DATA_HOME="$real" TMPDIR=rel CDPATH="$cdpath" bash -c \
    ". '$LIB'; isolate_godot_user_dir; [ -d \"\$XDG_DATA_HOME\" ] && echo exists; \
     echo \"\$XDG_DATA_HOME\"")"
  # A doubled path (cd printing the folder as well) is not a folder, so `exists` is missing.
  case "$out" in
    exists$'\n'/*|exists$'\n'[A-Za-z]:/*)
      ok "a relative TMPDIR gives an absolute user folder (CDPATH='$cdpath')" ;;
    *) fail "relative TMPDIR gave '$out' (CDPATH='$cdpath')" ;;
  esac
done

# 5. every script that launches Godot isolates. godot-import-lock.sh only imports the
# project, which never starts the game's autoloads, and the library helpers are covered
# through the scripts that source them (demo-defect-metrics.sh isolates its own runs).
# Matching is on the file, never through a pipe, so a large file cannot SIGPIPE a producer.
# A launch is a Godot variable (any name containing "godot", braced or not, with a default
# or [@], in matched quotes or none) in COMMAND POSITION, followed by a flag, "$@" or the
# line's end. Command position is the start of a line, after `|`, `;`, `&&`, `||` or `(`
# (so `$(`), or after `exec`, `env`, `timeout`, `run_bounded` or `run_in_isolated_user_dir`
# and their arguments. A variable anywhere else (an argument of echo, printf, command -v,
# `[ ]`, return) is not a launch. A literal `godot` is read the same way.
# Known limits, deliberately not widened: a variable whose name lacks "godot", a launch
# behind a command word not listed above, an isolation call that comes later in the
# file than a launch but runs first (a function defined above the call), and `|` or `;`
# inside quotes, which counts as a command position (`echo "a; $GODOT_BIN --version"`), so
# the scan can be too strict there but never too lax.
GODOT_BODY='\$(\{[A-Za-z_0-9]*[Gg][Oo][Dd][Oo][Tt][A-Za-z_0-9]*(:-[^}]*)?(\[@\])?\}|[A-Za-z_0-9]*[Gg][Oo][Dd][Oo][Tt][A-Za-z_0-9]*)'
GODOT_VAR='("'"$GODOT_BODY"'"|'"$GODOT_BODY"')'
# LEAD is a command position: a line start, `|` (so `||`), `;`, `&&`, or a `(` that does
# not follow `=` (an array assignment such as `X=(`, `X+=(`). The wrapper words are only
# read directly after a LEAD, so prose that mentions `env` is not a command position.
LEAD='(^[[:space:]]*|[|;][[:space:]]*|&&[[:space:]]*|(^|[^=])\([[:space:]]*)'
CMD_POS="$LEAD"'((exec|env|timeout|run_bounded|run_in_isolated_user_dir)[[:space:]]+([^|;&]*[[:space:]])?)?'
LAUNCH_RE="$CMD_POS($GODOT_VAR"'([[:space:]]+(-|"?\$@|"?\$\{@)|[[:space:]]*\\?$)|godot([[:space:]]+(-|"?\$@)|[[:space:]]*\\?$))'
TRAP_RE='^[[:space:]]*trap[[:space:]].*[[:space:]](EXIT|0)([[:space:]]+[A-Za-z0-9]+)*[[:space:]]*(#.*)?$'
# launcher_problems <file>: prints "launcher" for a Godot launcher, then one line for each
# way it breaks the rule. Prints nothing for a file that launches no Godot.
launcher_problems() {
  local f="$1"
  RE="$LAUNCH_RE" awk '!/^[[:space:]]*#/ && $0 ~ ENVIRON["RE"] { found = 1 } END { exit !found }' \
    "$f" || return 0
  echo launcher
  # Each launch needs its own cover: isolate_godot_user_dir no later in the file (its line may
  # be the launch's own), or run_in_isolated_user_dir in the same command, which may have begun
  # on an earlier line that ends in a backslash.
  RE="$LAUNCH_RE" awk '
      /^[[:space:]]*#/ { next }
      { command = (goes_on ? command " " : "") $0; goes_on = /\\$/ }
      /isolate_godot_user_dir/ { isolated = 1 }
      /isolate_godot_user_dir|run_in_isolated_user_dir/ { any = 1 }
      $0 ~ ENVIRON["RE"] && !isolated && command !~ /run_in_isolated_user_dir/ { bare = bare " " NR }
      END {
        if (bare == "") exit
        if (!any) print "launches Godot without an isolated user folder"
        else if (isolated) print "isolates only after its Godot launch on line" bare
        else print "wraps some Godot launches, but not the one on line" bare }' "$f"
  # A later `trap ... EXIT` would replace the folder's removal.
  if RE="$TRAP_RE" awk '/^[[:space:]]*isolate_godot_user_dir/ { on = 1 }
      on && $0 ~ ENVIRON["RE"] { found = 1 } END { exit !found }' "$f"; then
    echo "sets an EXIT trap after isolate_godot_user_dir"
  fi
}
# Every script the scan should find. A script that starts to launch Godot is added here, once it
# isolates; a script missing from what the scan found means that the pattern has gone stale.
EXPECTED_LAUNCHERS="tools/benchmark/run-benchmark.sh
tools/check.sh
tools/ci/install-export-templates.sh
tools/ci/melee-outcome-delta.sh
tools/demo/capture-frames.sh
tools/demo/compare-demos.sh
tools/demo/dump-state.sh
tools/demo/melee-penetration.sh
tools/lib/demo-defect-metrics.sh
tools/native/build.sh
tools/native/ship.sh
website/tools/dump-demo-states.sh
website/tools/record-demos.sh"
found_launchers=""
while IFS= read -r f; do
  problems="$(launcher_problems "$f")"
  [ -n "$problems" ] || continue
  found_launchers="$found_launchers${f#"$REPO_ROOT"/}
"
  while IFS= read -r line; do
    [ "$line" = launcher ] || fail "${f#"$REPO_ROOT"/} $line"
  done <<< "$problems"
done < <(find "$REPO_ROOT/tools" "$REPO_ROOT/website/tools" -name '*.sh' \
  -not -path '*/tests/*' -not -name godot-import-lock.sh -not -name isolated-user-dir.sh)
found_launchers="$(printf '%s' "$found_launchers" | LC_ALL=C sort)"
if [ "$found_launchers" = "$EXPECTED_LAUNCHERS" ]; then ok "found the expected Godot-launching scripts"
else fail "the Godot-launching scripts differ from EXPECTED_LAUNCHERS (< expected, > found):
$(diff <(printf '%s\n' "$EXPECTED_LAUNCHERS") <(printf '%s\n' "$found_launchers") || true)"; fi

# The scan itself: planted launchers, each in a shape the first pattern missed, must fail.
plant() { printf '%s\n' "$2" > "$tmp/$1.sh"; launcher_problems "$tmp/$1.sh" | grep -v '^launcher$' || true; }
# launcher_problems_of: everything the scan prints, so an empty result means "not a launcher".
launcher_problems_of() { printf '%s\n' "$2" > "$tmp/$1.sh"; launcher_problems "$tmp/$1.sh"; }
for shape in 'env "K=v" "${GODOT_RUN[@]}" \
  --rendering-driver x' '"${GODOT_BIN}" --headless' 'godot --headless' '"$GODOT_BIN" \
  --headless'; do
  if [ -n "$(plant planted "$shape")" ]; then ok "planted unisolated launcher is flagged"
  else fail "planted launcher not flagged: $shape"; fi
done
# One wrapped launch does not cover another that is not.
if [ -n "$(plant planted_half 'run_in_isolated_user_dir "$GODOT_BIN" --headless
"$GODOT_BIN" --version')" ]; then ok "a bare launch beside a wrapped one is flagged"
else fail "a bare launch beside a wrapped one was not flagged"; fi
if [ -n "$(plant planted_before 'run_in_isolated_user_dir "$GODOT_BIN" --headless
"$GODOT_BIN" --version
isolate_godot_user_dir')" ]; then ok "a bare launch between a wrapped one and the call is flagged"
else fail "a bare launch between a wrapped one and the call was not flagged"; fi
if [ -z "$(plant planted_split 'run_in_isolated_user_dir run_bounded 5 \
  "$GODOT_BIN" --headless')" ]; then ok "a wrapped launch over two lines passes"
else fail "a wrapped launch over two lines was flagged"; fi
if [ -z "$(plant planted_ok 'isolate_godot_user_dir
"$GODOT_BIN" --headless')" ]; then ok "an isolated launcher passes the scan"
else fail "an isolated launcher was flagged"; fi
if [ -n "$(plant planted_trap 'isolate_godot_user_dir
trap cleanup 0
"$GODOT_BIN" --headless')" ]; then ok "a later trap ... 0 is flagged"
else fail "a later trap ... 0 was not flagged"; fi
for later in 'trap cleanup EXIT INT TERM' 'trap cleanup 0 2 15' 'trap "rm x" EXIT # tidy'; do
  if [ -n "$(plant planted_multi "isolate_godot_user_dir
$later
\"\$GODOT_BIN\" --headless")" ]; then ok "a later '$later' is flagged"
  else fail "a later '$later' was not flagged"; fi
done
if [ -z "$(plant planted_sig "isolate_godot_user_dir
trap 'echo 0' INT
\"\$GODOT_BIN\" --headless")" ]; then ok "a trap on another signal is not flagged"
else fail "a trap on INT was flagged"; fi
if [ -n "$(plant planted_comment '# call isolate_godot_user_dir here
"$GODOT_BIN" --headless')" ]; then ok "a comment naming the helper does not isolate"
else fail "a comment naming the helper passed the scan"; fi
# More launch forms, each unisolated, must be found.
for shape in '$GODOT_BIN --headless' '"${GODOT_BIN:-godot}" --headless' '"$GODOT_BIN" "$@"' \
  'X="$("$GODOT_BIN" --version)"' 'out="$("$GODOT_BIN" --headless)"' 'godot "$@"' \
  'X="$(run_bounded 5 "$GODOT_BIN" --version)"' 'X="$(timeout 5 "$GODOT_BIN" --version)"' \
  'X="$(env A=1 "$GODOT_BIN" --version)"' '(exec "$GODOT_BIN" --headless)' \
  'a || "$GODOT_BIN" -x' \
  'a | "$GODOT_BIN" -x' 'cd x && "$GODOT_BIN" -x' 'exec "$GODOT_BIN" "$@"' \
  'run_bounded 5 "$GODOT_BIN" \
  --x' 'run_bounded 5 "$my_godot" --headless' \
  'run_bounded 5 "${GODOT_ARGS[@]}" \
  --x' 'run_bounded 5 godot \
  --x' 'exec godot'; do
  if [ -n "$(plant planted_form "$shape")" ]; then ok "planted launch form is flagged: $shape"
  else fail "planted launch form not flagged: $shape"; fi
done
# Mentions of the variable that are not launches must not make a file a launcher.
for shape in 'info "Using $GODOT_BIN"' 'echo $GODOT_BIN' 'warn "bad binary: $GODOT_BIN"' \
  'printf "godot=%s\n" "${GODOT_VERSION:-unknown}"' 'GODOT_BIN="${GODOT_BIN:-godot}"' \
  'if ! have "$GODOT_BIN"; then' 'RUN=("$GODOT_BIN")' 'echo "missing $GODOT_BIN"' \
  'GODOT_RUN=("$GODOT_BIN" --headless)' 'GODOT_RUN+=("$GODOT_BIN" --headless)' \
  'ARGS=("$GODOT_BIN" --version)' 'echo "check env for $GODOT_BIN --version"' \
  'echo "check env for" "$GODOT_BIN"' \
  'echo "$GODOT_BIN --version failed"' 'command -v "$GODOT_BIN"' \
  'if [ "$needs_godot" -ne 1 ]; then' "printf 'godot=%s\\n' \"\${GODOT_VERSION:-unknown}\"" 'return "$GODOT_BIN" -1' \
  "echo \"'\$GODOT_BIN' --version failed\"" 'GODOT_BIN="$GODOT_BIN" ./other.sh --x'; do
  if [ -z "$(launcher_problems_of planted_non "$shape")" ]; then ok "not a launch: $shape"
  else fail "wrongly read as a launch: $shape"; fi
done
# The folder must exist before the first launch, but the call may share the launch's line.
if [ -n "$(plant planted_late '"$GODOT_BIN" --headless
isolate_godot_user_dir')" ]; then ok "isolating after the first launch is flagged"
else fail "isolating after the first launch was not flagged"; fi
if [ -z "$(plant planted_same 'run_in_isolated_user_dir run_bounded 5 "$GODOT_BIN" --headless')" ]; then
  ok "a wrapped launch on one line passes"
else fail "a wrapped launch on one line was flagged"; fi

if [ "$FAILURES" -ne 0 ]; then
  echo "$FAILURES failure(s)"
  exit 1
fi
