# tools/lib/demo-catalog-selection.sh -- shared helper: narrow a catalog walk to the
# clips SPARTA_DUMP_CLIPS names, and refuse a narrowing that would select nothing.
#
# Sourced by website/tools/record-demos.sh (whose variable is SPARTA_RECORD_CLIPS),
# website/tools/dump-demo-states.sh and tools/ci/website-demo-defect-sweep.sh
# from the tree the SCRIPT lives in, never from the tree whose catalog is being walked:
# the demo diff dumps the merge-base tree with the PR's dump script, and that tree's
# demo-catalog.sh may predate these helpers. Keeping them here (rather than inside the
# catalog) means the script always finds them, whichever catalog it loaded. Reads the
# DEMOS array the catalog defines; not executable on its own.

# demo_catalog_selected <clip-name> <selection>
#
# True when <selection> (a comma-separated list of clip names, e.g. the
# SPARTA_DUMP_CLIPS environment variable) is empty or names the clip. Whitespace
# around a name is ignored, so "a, b" selects both. Both catalog consumers narrow their
# row loop through this one predicate, so a narrowed dump and the sweep judging it agree
# on which rows exist: a clip the dump skipped is not a "no transcript" finding when the
# sweep was narrowed the same way.
demo_catalog_selected() {
  local want="$1" selection="$2" name
  local -a names
  [ -n "$selection" ] || return 0
  IFS=',' read -r -a names <<<"$selection"
  for name in "${names[@]}"; do
    name="${name#"${name%%[![:space:]]*}"}"
    name="${name%"${name##*[![:space:]]}"}"
    [ "$name" = "$want" ] && return 0
  done
  return 1
}

# demo_catalog_check_selection <selection> [variable-name]
#
# [variable-name] is the setting the errors name (default: SPARTA_DUMP_CLIPS).
# Fails (exit 1, saying why on stderr) when <selection> names a clip the catalog does
# not have, or is non-empty yet names nothing at all ("," or whitespace). Either would
# otherwise select nothing, and a dump or sweep of nothing exits 0 with an empty tree --
# the one outcome a diagnostic dispatch cannot tell from "the clip was dumped and is
# clean". Call it once, before the row loop.
demo_catalog_check_selection() {
  local selection="$1" setting="${2:-SPARTA_DUMP_CLIPS}" name spec catalog_name unknown="" named=0
  local -a names
  [ -n "$selection" ] || return 0
  IFS=',' read -r -a names <<<"$selection"
  for name in "${names[@]}"; do
    name="${name#"${name%%[![:space:]]*}"}"
    name="${name%"${name##*[![:space:]]}"}"
    # A stray comma ("a,,b", "a,") yields an empty name; that is not a misspelt clip.
    [ -n "$name" ] || continue
    named=$((named + 1))
    for spec in "${DEMOS[@]}"; do
      catalog_name="${spec%%|*}"
      [ "$catalog_name" = "$name" ] && continue 2
    done
    unknown="$unknown $name"
  done
  if [ "$named" -eq 0 ]; then
    echo "error: $setting is set but names no clip (unset it to select every row)" >&2
    return 1
  fi
  [ -z "$unknown" ] && return 0
  echo "error: $setting names clips not in website/tools/demo-catalog.sh:$unknown" >&2
  return 1
}

# demo_catalog_use_set <tree> <set>
#
# Which clips a walk covers: "catalog" (or empty) keeps the DEMOS array as the catalog
# defines it. "others" replaces it with one row for every scripted-input file in <tree>'s
# demos/inputs that no catalog row plays, named by the file's own name: those clips are on
# no page of the site, so nothing judged them on main. A row's length comes from the
# script's own fixed_fps and max_frames, else from the pull-request manifest
# (demos/demo.*.json) that plays it, else from the last tick the script itself names.
# Call it before demo_catalog_check_selection, so a narrowing names clips of the same set.
demo_catalog_use_set() {
  local tree="$1" set="${2:-catalog}" input name spec row
  local -A played=()
  local -a rows=()
  case "$set" in
    catalog) return 0 ;;
    others) ;;
    *) echo "error: SPARTA_DEMO_SET must be 'catalog' or 'others', got '$set'" >&2; return 1 ;;
  esac
  for spec in "${DEMOS[@]}"; do
    IFS='|' read -r _ name _ <<<"$spec"
    played["$name"]=1
  done
  local manifests
  # {"demos/inputs/a.json": [fixed_fps, max_frames], ...}, from every manifest at once.
  manifests="$(jq -n '[inputs | select(.input != null and .max_frames != null)
    | {key: (.input | ltrimstr("res://")), value: [.fixed_fps // 30, .max_frames]}] | from_entries' \
    "$tree"/demos/demo.*.json)" || return 1
  for input in "$tree"/demos/inputs/*.json; do
    name="demos/inputs/$(basename "$input")"
    [ -z "${played[$name]:-}" ] || continue
    row="$(jq -r --arg source "$name" --argjson manifests "$manifests" '
      ([(.steps // [])[].tick, (.state // [])[], (.expect // [])[].tick]
        | flatten | map(select(type == "number")) | max // 0) as $last
      | (if .max_frames != null then [.fixed_fps // 30, .max_frames]
         else $manifests[$source] // [30, (($last / 2 | ceil) + 60)] end) as $length
      | [($source | ltrimstr("demos/inputs/") | rtrimstr(".json")), $source, $length[0], $length[1], 640, "input"]
      | map(tostring) | join("|")' "$input")" || {
      echo "error: cannot read $name" >&2
      return 1
    }
    rows+=("$row")
  done
  DEMOS=("${rows[@]}")
}
