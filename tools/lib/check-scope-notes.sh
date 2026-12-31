# tools/lib/check-scope-notes.sh -- shared helper: say what a tools/check.sh run did not look at.
#
# Two ways a green run can mislead: a check that reads only committed lines passes over edits
# not committed yet, and a hand-written list of checks can leave out one that CI runs on this
# diff. Both get one warning under the summary; neither changes the exit status.
#
# Sourced by tools/check.sh, after it defines warn(); not executable on its own.

# check_scope_paths <check>
#
# The files a check has something to say about, as git pathspecs, one a line. Nothing for a
# check that no diff calls for by itself (coverage, links, demo_defects).
check_scope_paths() {
  case "$1" in
    validate|test) printf '%s\n' '*.gd' '*.tscn' '*.tres' 'project.godot' ;;
    chars)         printf '%s\n' '*.gd' '*.sh' '*.md' '*.qmd' '*.R' ;;
    comments|units|lint) printf '%s\n' '*.gd' ;;
    file_length)   printf '%s\n' 'scripts/*.gd' ;;
    shell_tests)   printf '%s\n' 'tools/*.sh' 'website/tools/*.sh' ;;
    markdown)      printf '%s\n' '*.md' ;;
    own_links)     printf '%s\n' '*.md' '*.qmd' '*.html' ;;
  esac
}

# note_uncommitted_edits <repo> <check>...
#
# Warn, for each named check that reads committed lines, that it passed over uncommitted edits
# to files it covers (new files included).
note_uncommitted_edits() {
  local repo="$1" check dirty p what
  shift
  for check in "$@"; do
    local -a paths=()
    what="It checks committed lines"
    # Only one of the three parts of the Markdown check passes over tracked edits.
    [ "$check" = markdown ] && what="Its search for spliced list items reads committed lines"
    case "$check" in
      chars) paths=('*.gd' '*.sh') ;;   # its docs half reads the working tree
      comments|units|file_length|markdown)
        while IFS= read -r p; do paths+=("$p"); done < <(check_scope_paths "$check") ;;
      *) continue ;;
    esac
    dirty="$(git -C "$repo" status --porcelain --untracked-files=all -- "${paths[@]}" | wc -l | tr -d ' ')"
    [ "$dirty" -gt 0 ] || continue
    warn "$check: $dirty file(s) with uncommitted edits. $what, so commit and run it again."
  done
}

# note_omitted_checks <repo> <base> <candidates> <check>...
#
# Warn for each check in <candidates> (space-separated) that this diff calls for and the run
# left out: the diff is <base>...HEAD plus what is not committed yet.
note_omitted_checks() {
  local repo="$1" base="$2" candidates="$3" check p first
  shift 3
  for check in $candidates; do
    case " $* " in *" $check "*) continue ;; esac
    local -a paths=()
    while IFS= read -r p; do paths+=("$p"); done < <(check_scope_paths "$check")
    [ ${#paths[@]} -gt 0 ] || continue
    # The first such file; a new script is all that file_length looks at.
    if [ "$check" = file_length ]; then
      first="$(git -C "$repo" diff --diff-filter=A --name-only "$base" -- "${paths[@]}" | sed -n 1p)"
    else
      first="$(git -C "$repo" diff --name-only "$base" -- "${paths[@]}" | sed -n 1p)"
    fi
    [ -n "$first" ] || continue
    warn "$check was not asked for, but this diff calls for it ($first)."
  done
}
