#!/usr/bin/env bash
# Gather helpers for .github/workflows/publish-site.yml, whose parallel jobs each record
# a share of website/tools/demo-catalog.sh. A clip that is not in the gathered folder
# disappears from the live site at the next deploy, so the workflow asks what is missing
# and fills it from an earlier run. Two modes:
#
#   website-demo-gather.sh missing <project-dir> <media-dir>
#     Prints the catalog clips <media-dir> does not hold, comma-separated, in catalog
#     order (an empty line when it holds them all). A clip is held when both its .mp4
#     and its .jpg poster are there and not empty.
#
#   website-demo-gather.sh fill <project-dir> <media-dir> <earlier-dir> <out-md>
#     Copies each missing clip and its poster from <earlier-dir>, which may be absent,
#     and appends to <out-md> which clips were filled and which are still missing. Only
#     clips in the catalog are copied, so one that was removed does not come back.
#
# Exit: 0; 2 on a usage error or an unreadable catalog.
set -euo pipefail

usage() {
  echo "usage: $0 missing <project-dir> <media-dir>" >&2
  echo "       $0 fill <project-dir> <media-dir> <earlier-dir> <out-md>" >&2
  exit 2
}

# has_clip <dir> <name>
has_clip() {
  [ -s "$1/$2.mp4" ] && [ -s "$1/$2.jpg" ]
}

# missing_clips <media-dir>: one name per line.
missing_clips() {
  local spec name
  for spec in "${DEMOS[@]}"; do
    name="${spec%%|*}"
    has_clip "$1" "$name" || printf '%s\n' "$name"
  done
}

# list_line <label> <name>...: a Markdown bullet, or nothing when there are no names.
list_line() {
  local label="$1"
  shift
  [ "$#" -gt 0 ] || return 0
  printf -- '- %s (%s): %s\n' "$label" "$#" "$(printf '%s\n' "$@" | paste -sd, - | sed 's/,/, /g')"
}

mode="${1:-}"
case "$mode" in
  missing) [ "$#" -eq 3 ] || usage ;;
  fill) [ "$#" -eq 5 ] || usage ;;
  *) usage ;;
esac

catalog="$2/website/tools/demo-catalog.sh"
[ -f "$catalog" ] || { echo "no demo catalog at $catalog" >&2; exit 2; }
# shellcheck source=../../website/tools/demo-catalog.sh
. "$catalog"
media="$3"

if [ "$mode" = missing ]; then
  missing_clips "$media" | paste -sd, -
  exit 0
fi

earlier="$4"
out_md="$5"
filled=()
absent=()
mkdir -p "$media"
while IFS= read -r clip; do
  [ -n "$clip" ] || continue
  if has_clip "$earlier" "$clip"; then
    cp -f "$earlier/$clip.mp4" "$earlier/$clip.jpg" "$media/"
    filled+=("$clip")
  else
    absent+=("$clip")
  fi
done < <(missing_clips "$media")
{
  printf '#### Demo clips not re-recorded\n\n'
  list_line "Kept from an earlier run" ${filled[@]+"${filled[@]}"}
  list_line "Missing from the site" ${absent[@]+"${absent[@]}"}
} >> "$out_md"
