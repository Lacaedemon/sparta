# shellcheck shell=bash
# How many battle ticks a website clip covers. Source this file.

# demo_clip_ticks <tree> <source> <fixed_fps> <max_frames>
#   A battle runs 60 ticks for each second of film, unless the clip's script changes the
#   speed of the battle. Such a script says how far it goes, as "covers_ticks".
demo_clip_ticks() {
  local said=""
  if [ -f "$1/$2" ]; then
    said="$(jq -r '.covers_ticks // empty' "$1/$2")" || return 1
  fi
  echo "${said:-$(( $4 * 60 / $3 ))}"
}
