#!/usr/bin/env bash
# Shard helpers for .github/workflows/website-demo-diff.yml, and for the clip recording
# in .github/workflows/publish-site.yml (`clips` only, for SPARTA_RECORD_CLIPS).
#
# The demo diff dumps every clip of website/tools/demo-catalog.sh for the PR head and its
# merge-base. One serial sweep outgrew a single step's time limit, so the workflow splits
# the catalog across parallel dump jobs (one per side and shard) and a gather job merges
# the results. Two modes:
#
#   website-demo-shards.sh clips <project-dir> <shard-index> <shard-count>
#     Prints the comma-separated clip names shard <shard-index> (1-based) dumps, ready for
#     SPARTA_DUMP_CLIPS. The catalog is the project tree's own, falling back to this
#     repo's when the tree predates it (the rule dump-demo-states.sh follows). Clips go
#     longest-processing-time-first to the lightest shard (ties to the lower index, then
#     by name), weighing each clip by the physics ticks it covers (demo_clip_ticks),
#     which is what a headless fixed-fps dump spends its time on. The split is
#     deterministic and covers every clip exactly once. A shard past the clip count gets
#     an empty list: the caller must skip the dump then, since an empty
#     SPARTA_DUMP_CLIPS means the WHOLE catalog.
#
#   website-demo-shards.sh report <status-dir> <shard-count> <pr-tree> <base-tree> \
#                                 <pr-transcripts> <base-transcripts> <out-md>
#     Checks that every (side, shard) dump job reported success. A side is "pr" or "base";
#     its report is <status-dir>/<side>-<shard>.status: line 1 is the job's outcome, any
#     further lines name the clip directories it dumped. A "success" whose listed
#     directories, or any clip the shard was assigned, are not all in that side's
#     transcript tree (an upload or download that failed, or a dump that stopped short)
#     is "transcripts-missing"; one whose directory is there but empty is
#     "transcripts-empty", worded separately. actions/upload-artifact uploads files only
#     (findFilesToUpload in its src/shared/search.ts skips every directory), so a clip
#     that dumped nothing does not come back as an empty directory but as a missing one,
#     and the "transcripts-missing" wording names that case too. A missing file (the job died or hit its time
#     limit before reporting) or any outcome but "success" marks the shard incomplete.
#     The clips of an incomplete shard are removed from BOTH transcript trees, so a
#     clip with only one side's dump is never compared (it would read as added or
#     removed), and are named in <out-md>, which is left empty when every shard
#     succeeded. Always exits 0 on a readable input: the verdict is the markdown, so
#     the comment still posts.
#
# Environment:
#   DEMO_DIFF_SHARD_SIDES  Sides to expect (default: "pr base").
#
# Exit: 0; 2 on a usage error or an unreadable catalog.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
# shellcheck source=../lib/demo-clip-ticks.sh
. "$REPO_ROOT/tools/lib/demo-clip-ticks.sh"

usage() {
  echo "usage: $0 clips <project-dir> <shard-index> <shard-count>" >&2
  echo "       $0 report <status-dir> <shard-count> <pr-tree> <base-tree>" \
    "<pr-transcripts> <base-transcripts> <out-md>" >&2
  exit 2
}

is_positive_int() {
  case "$1" in ''|*[!0-9]*) return 1 ;; esac
  [ $(( 10#$1 )) -ge 1 ]
}

# shard_clips <project-dir> <index> <count>: the shard's clip names, one per line, sorted.
shard_clips() {
  local project="$1" index="$2" count="$3" catalog
  catalog="$project/website/tools/demo-catalog.sh"
  [ -f "$catalog" ] || catalog="$REPO_ROOT/website/tools/demo-catalog.sh"
  [ -f "$catalog" ] || { echo "no demo catalog at $catalog" >&2; exit 2; }
  (
    # shellcheck disable=SC1090
    . "$catalog"
    for spec in "${DEMOS[@]}"; do
      IFS='|' read -r name source fps frames _rest <<<"$spec"
      printf '%s\t%s\n' "$name" "$(demo_clip_ticks "$project" "$source" "$fps" "$frames")"
    done
  ) \
    | LC_ALL=C sort -t "$(printf '\t')" -k2,2nr -k1,1 \
    | awk -F'\t' -v count="$count" -v want="$index" '
        {
          best = 1
          for (s = 2; s <= count; s++) if (load[s] < load[best]) best = s
          load[best] += $2
          if (best == want) print $1
        }
      ' \
    | LC_ALL=C sort
}

mode="${1:-}"
case "$mode" in
  clips)
    [ "$#" -eq 4 ] || usage
    is_positive_int "$3" && is_positive_int "$4" || usage
    index=$(( 10#$3 )); count=$(( 10#$4 ))
    [ "$index" -le "$count" ] || usage
    shard_clips "$2" "$index" "$count" | paste -sd, -
    ;;
  report)
    [ "$#" -eq 8 ] || usage
    status_dir="$2"; count="$3"; pr_tree="$4"; base_tree="$5"
    pr_out="$6"; base_out="$7"; out_md="$8"
    is_positive_int "$count" || usage
    count=$(( 10#$count ))
    : > "$out_md"
    drop_list="$(mktemp)"
    trap 'rm -f "$drop_list"' EXIT
    for side in ${DEMO_DIFF_SHARD_SIDES:-pr base}; do
      case "$side" in
        pr) tree="$pr_tree" ;;
        base) tree="$base_tree" ;;
        *) echo "unknown side '$side'" >&2; exit 2 ;;
      esac
      for k in $(seq 1 "$count"); do
        status_file="$status_dir/$side-$k.status"
        outcome="missing"
        [ -f "$status_file" ] && outcome="$(head -n 1 "$status_file" | tr -d '[:space:]')"
        if [ "$outcome" = "success" ]; then
          # A success whose transcripts did not arrive (a failed upload or download) is
          # not one: every clip directory the job listed, and every clip the shard was
          # assigned, must be on this side's tree, and none may be empty. A shard that
          # dumped fewer clips than it was assigned still reports success, so the
          # assignment is the check, not only the listing.
          [ "$side" = pr ] && side_out="$pr_out" || side_out="$base_out"
          assigned="$(shard_clips "$tree" "$k" "$count")"
          is_empty=0
          while IFS= read -r listed; do
            [ -n "$listed" ] || continue
            if [ ! -d "$side_out/$listed" ]; then outcome="transcripts-missing"; is_empty=0; break; fi
            [ -n "$(ls -A "$side_out/$listed")" ] || is_empty=1
          done < <({ tail -n +2 "$status_file"; printf '%s\n' "$assigned"; } | LC_ALL=C sort -u)
          # A missing directory outranks an empty one.
          [ "$is_empty" -eq 0 ] || outcome="transcripts-empty"
        fi
        [ "$outcome" = "success" ] && continue
        clips="$(shard_clips "$tree" "$k" "$count" | paste -sd, - | sed 's/,/, /g')"
        if [ ! -s "$out_md" ]; then
          printf '%s\n' '#### Incomplete shards' '' \
            "These dump shards are incomplete, so their clips were NOT compared on either side:" \
            '' >> "$out_md"
        fi
        if [ "$outcome" = "missing" ]; then
          reason="no result reported (the job crashed or hit its time limit)"
        elif [ "${outcome#setup-}" != "$outcome" ]; then
          reason="setup ended \`${outcome#setup-}\` before the dump"
        elif [ "${outcome#upload-}" != "$outcome" ]; then
          reason="the transcript upload ended \`${outcome#upload-}\`"
        elif [ "$outcome" = "transcripts-missing" ]; then
          reason="the dump finished but its transcripts did not all arrive (a clip that dumped nothing arrives as missing)"
        elif [ "$outcome" = "transcripts-empty" ]; then
          reason="the dump finished but a clip directory arrived empty"
        else
          reason="dump step ended \`$outcome\`"
        fi
        printf -- '- `%s` side, shard %s of %s: %s. Not compared: %s\n' \
          "$side" "$k" "$count" "$reason" "${clips:-none}" >> "$out_md"
        # Queue the clips for dropping from both trees (a half-dumped or one-sided clip
        # must not read as a content change, or as added or removed). Dropping waits
        # until every shard has been judged: an earlier drop must not make a later,
        # healthy shard's listed directory look missing.
        shard_clips "$tree" "$k" "$count" >> "$drop_list"
      done
    done
    while IFS= read -r clip; do
      [ -n "$clip" ] || continue
      rm -rf "${pr_out:?}/$clip" "${base_out:?}/$clip"
    done < "$drop_list"
    ;;
  *) usage ;;
esac
