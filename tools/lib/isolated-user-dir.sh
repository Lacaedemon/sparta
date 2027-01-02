# tools/lib/isolated-user-dir.sh -- shared helper: give a script's Godot runs a user
# folder of their own.
#
# Sourced by every shell script that launches Godot (tools/check.sh, tools/demo/*.sh,
# tools/benchmark/run-benchmark.sh, website/tools/*.sh, ...); not executable on its own.
#
# Why: Godot's `user://` is a per-project folder shared by every Godot on the PC, and
# Settings.gd, the replay store and the melee-run store all write there. A test run
# that changes a setting (or is killed before it puts the old value back), or several
# runs at once, would rewrite the player's real settings.cfg -- and a saved setting
# changes what a clip shows. project.godot sets no use_custom_user_dir, so the folder
# is %APPDATA%/Godot/app_userdata/Sparta on Windows and $XDG_DATA_HOME/godot/app_userdata/
# Sparta on Linux. Pointing those two variables at an empty folder makes each run start
# from the defaults and leave the real folder alone.
#
# On macOS the folder hangs off $HOME (~/Library/Application Support/Godot/app_userdata/
# Sparta). Moving HOME for a whole script would also move git's and gh's config, so only
# Godot itself is started with another HOME: GODOT_BIN becomes a small script that does it.

# _godot_user_dir_follows_home: whether this is such a PC.
_godot_user_dir_follows_home() {
  case "${OSTYPE:-}" in darwin*) return 0 ;; esac
  return 1
}

# _give_godot_a_home <folder>: have every $GODOT_BIN started from here on take <folder> for its
# HOME, on macOS. A script started by another one finds GODOT_BIN set up already, and only names
# its own folder. A binary that is not there is left as it is, for the caller to complain of.
_give_godot_a_home() {
  _godot_user_dir_follows_home || return 0
  export SPARTA_GODOT_HOME="$1"
  if [ -n "${SPARTA_GODOT_AT_HOME:-}" ] && [ "${GODOT_BIN:-}" = "$SPARTA_GODOT_AT_HOME" ]; then
    return 0
  fi
  local real
  real="$(command -v "${GODOT_BIN:-godot}")" || return 0
  printf '#!/usr/bin/env bash\nHOME="$SPARTA_GODOT_HOME" exec %q "$@"\n' "$real" > "$1/godot-at-home" || return 1
  chmod +x "$1/godot-at-home" || return 1
  export SPARTA_GODOT_AT_HOME="$1/godot-at-home"
  export GODOT_BIN="$SPARTA_GODOT_AT_HOME"
}

# _new_godot_user_dir: print the path of a new empty folder for Godot to use.
_new_godot_user_dir() {
  local dir
  dir="$(mktemp -d "${TMPDIR:-/tmp}/sparta-userdir.XXXXXX")" || return 1
  # A relative TMPDIR gives a relative path, and Godot ignores a relative XDG_DATA_HOME.
  # An empty CDPATH stops cd from printing the folder itself when CDPATH is set.
  dir="$(CDPATH='' cd -- "$dir" && pwd)" || return 1
  # Godot is a native program: on Windows hand it a path it can open, not an MSYS one.
  if command -v cygpath >/dev/null 2>&1; then
    dir="$(cygpath -m "$dir")" || return 1
  fi
  printf '%s\n' "$dir"
}

# _remove_godot_user_dir <folder>: remove it. A folder that cannot be removed (a handle still
# open on Windows) is named on stderr, and never changes the caller's status or aborts it.
_remove_godot_user_dir() {
  rm -rf "$1" || { echo "warning: could not remove the scratch user folder $1" >&2 || :; }
  return 0
}

# run_in_isolated_user_dir <cmd...>
#
# For a sourced library function that cannot own the script's EXIT trap: runs one command
# with a new empty user folder and removes the folder as soon as the command returns.
# Returns the command's own status.
run_in_isolated_user_dir() {
  # Locals are dynamically scoped, so a wrapped shell function that sets a global `dir` or
  # `rc` would reach them; the prefixed names make that collision implausible. The command
  # runs in this shell, not a subshell: run_bounded sets a warn-once global that a subshell
  # would lose.
  local _sparta_dir _sparta_status=0
  _sparta_dir="$(_new_godot_user_dir)" || return 1
  if _godot_user_dir_follows_home; then
    HOME="$_sparta_dir" SPARTA_GODOT_HOME="$_sparta_dir" "$@" || _sparta_status=$?
  else
    APPDATA="$_sparta_dir" XDG_DATA_HOME="$_sparta_dir" "$@" || _sparta_status=$?
  fi
  _remove_godot_user_dir "$_sparta_dir"
  return "$_sparta_status"
}

# isolate_godot_user_dir
#
# Creates an empty scratch folder, exports APPDATA and XDG_DATA_HOME to it so every
# Godot started afterwards by this shell or its children uses it, and removes it on exit.
# On Windows it first exports PYTHONUSERBASE and GH_CONFIG_DIR at their current places, so
# Python's user packages and gh's config do not move with APPDATA.
# On macOS it points GODOT_BIN at a script that gives Godot alone the folder as its HOME, so a
# script must start Godot through $GODOT_BIN and read that after this call.
# The removal is added to any EXIT trap already set, so call this AFTER the script's own
# `trap ... EXIT` line; one set later would replace the removal.
# Each call makes a new folder, so concurrent runs never share one.
isolate_godot_user_dir() {
  local dir prev
  dir="$(_new_godot_user_dir)" || return 1
  # Other tools find their per-user files under the same variable: Python's user
  # site-packages (gdtoolkit's gdlint) and gh's config. Pin them where they are now.
  # Only on Windows, where those tools read APPDATA; gh prefers XDG_CONFIG_HOME when set.
  case "${OSTYPE:-}" in
    msys*|cygwin*|win32*)
      if [ -n "${APPDATA:-}" ]; then
        export PYTHONUSERBASE="${PYTHONUSERBASE:-$APPDATA/Python}"
        if [ -z "${XDG_CONFIG_HOME:-}" ]; then
          export GH_CONFIG_DIR="${GH_CONFIG_DIR:-$APPDATA/GitHub CLI}"
        fi
      fi ;;
  esac
  export APPDATA="$dir" XDG_DATA_HOME="$dir"
  _give_godot_a_home "$dir" || return 1
  # `trap -p EXIT` prints `trap -- '<cmd>' EXIT`; eval re-reads that quoting into $1.
  prev="$(trap -p EXIT)"
  if [ -n "$prev" ]; then
    eval "set -- ${prev#trap -- }"
    prev="$1"
  fi
  # Removal first: under `set -e` a failing earlier trap would otherwise skip it. A removal
  # that fails is ignored, and the script's own status is put back before the earlier trap
  # runs (`(exit n) && :` sets $? to n without tripping set -e).
  # printf %q makes each piece one safe word, so a quote inside the earlier command
  # cannot break the rebuilt trap; eval re-reads the earlier command at exit.
  # shellcheck disable=SC2064  # $dir and $prev are meant to be expanded now
  trap "_sparta_rc=\$?; _remove_godot_user_dir $(printf '%q' "$dir")${prev:+; (exit \$_sparta_rc) && :; eval $(printf '%q' "$prev")}" EXIT
}
