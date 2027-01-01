# tools/lib/demo-defect-metrics.sh -- shared helper: run the DemoDefects analyzer
# (tools/demo/analyze_transcript.gd) over ONE clip's transcript directory and reduce
# its verdicts to a compact, printable status.
#
# Sourced by the two consumers that judge website-catalog transcripts; not executable
# on its own:
#   - tools/ci/website-demo-defect-delta.sh   both sides of a PR's changed clips
#   - tools/ci/website-demo-defect-sweep.sh   every catalog clip, absolutely, on main
#
# Why this is shared rather than copied: both consumers need the identical reduction,
# including a subtle guard that is easy to get wrong and fails SILENTLY when it is --
# a transcript carrying only `expect:` verdicts has not had the physics metrics run at
# all, so it must report "n/a" rather than a confident "clean". Two hand-maintained
# copies of that rule would drift, and the drift would read as a passing scan.
#
# Environment:
#   GODOT_BIN              Godot 4.7 binary (default: godot).
#   DEMO_DEFECT_JSON_DIR   When set, every analyzer run's raw JSON line is also kept
#                          as <dir>/<transcript-parent>--<clip>.json (the parent
#                          directory names the side, e.g. transcripts-pr--cycle_charge),
#                          so a caller can read the per-verdict worst/threshold numbers
#                          the compact status below drops, or attach them as an artifact.
#
# Requires `jq` on PATH; callers check for it and degrade themselves.

# Each analyzer run gets an empty user folder (the analyzer boots the game's autoloads).
# shellcheck source=isolated-user-dir.sh
. "$(dirname "${BASH_SOURCE[0]}")/isolated-user-dir.sh"

# demo_clip_script_source <clip-name> <tree>
#
# Absolute path to the file the analyzer should read `expect`/`defect_exemptions` from
# for the catalog row named <clip-name>, or empty when it has none. The caller must have
# sourced the tree's own website/tools/demo-catalog.sh first, so DEMOS is in scope.
#
# type=input rows carry their own scripted-input file, which already declares both keys
# (see demos/README.md). type=replay rows have no input script, but MAY carry a sidecar
# file at the replay's own path with its .json extension replaced by .defects.json (e.g.
# demos/charge_demo.json -> demos/charge_demo.defects.json); when that sidecar exists in the
# tree, it is returned the same way, since the analyzer reads only the two declaration
# keys from whatever `--script` points at and does not care whether the file is also a
# playable replay. A replay row with no such sidecar returns empty, as before.
demo_clip_script_source() {
  local want="$1" tree="$2" spec NAME SOURCE FIXED_FPS MAX_FRAMES WIDTH TYPE sidecar
  for spec in "${DEMOS[@]}"; do
    IFS='|' read -r NAME SOURCE FIXED_FPS MAX_FRAMES WIDTH TYPE <<<"$spec"
    if [ "$NAME" = "$want" ]; then
      if [ "${TYPE:-replay}" = "input" ]; then
        printf '%s' "$tree/$SOURCE"
        return 0
      fi
      # ${SOURCE%.json} is a no-op on a SOURCE that does not end in .json, which would
      # otherwise let this silently build (and possibly match) a bogus sidecar path
      # instead of correctly reporting the row as having none. Require the suffix.
      case "$SOURCE" in
        *.json)
          sidecar="$tree/${SOURCE%.json}.defects.json"
          if [ -f "$sidecar" ]; then
            printf '%s' "$sidecar"
          fi
          ;;
      esac
      return 0
    fi
  done
  return 0
}

# demo_sidecar_shape_ok <path>
#
# True when <path> is a valid demos/*.defects.json sidecar shape: a top-level JSON
# object whose `expect` key, if present, is an array, and whose `defect_exemptions`
# key, if present, is an object. Both keys are optional, and any other key is
# tolerated -- the analyzer only reads these two. False on malformed JSON, a
# non-object top level, or either key present with the wrong type.
demo_sidecar_shape_ok() {
  local path="$1"
  jq -e 'type == "object"
        and ((has("expect") | not) or (.expect | type == "array"))
        and ((has("defect_exemptions") | not) or (.defect_exemptions | type == "object"))' \
        "$path" >/dev/null 2>&1
}

# demo_defect_verdict <transcript-dir> <script-source-or-empty> <tree>
#
# Prints one line: "<analyzer-rc><TAB><status>", where <status> is
#   "metric (uidN), ..."  the failing metrics, when the clip has any, then any verdict
#                          that passed with a warning, as "metric (uidN) [warn]" (a status
#                          the analyzer reports without failing the clip, such as a drill
#                          stalled at the clip's end)
#                          With DEMO_DEFECT_SHOW_EXCUSED=1, a fault that the clip's script
#                          excuses is listed too, as "metric (uidN) [excused] [warn]".
#   "clean"               every verdict passed, none with a warning
#   "n/a"                 the transcript cannot be judged (no snapshots, or a
#                          transcript predating the FULL-dump schema, so only
#                          expect-verdicts came back and no physics metric ran)
#
# The rc is the analyzer's OWN exit status, captured through a temp file rather than a
# pipe: `godot ... | grep` would yield grep's status, not Godot's, which silently loses
# the rc 3 ("the clip's own expect/defect_exemptions block is malformed, so NOTHING was
# judged") that callers must gate on rather than treat as a clean scan.
# Per analyze_transcript.gd: 0 = all passed, 1 = a defect, 2 = unusable input,
# 3 = malformed declarations in the demo script itself.
demo_defect_verdict() {
  local dir="$1" script_src="$2" tree="$3"
  local godot="${GODOT_BIN:-godot}"
  local raw status rc=0 tmp
  tmp="$(mktemp)"
  if [ -n "$script_src" ]; then
    run_in_isolated_user_dir "$godot" --headless --path "$tree" \
      -s tools/demo/analyze_transcript.gd -- \
      "$dir" --json --script "$script_src" >"$tmp" 2>/dev/null || rc=$?
  else
    run_in_isolated_user_dir "$godot" --headless --path "$tree" \
      -s tools/demo/analyze_transcript.gd -- \
      "$dir" --json >"$tmp" 2>/dev/null || rc=$?
  fi
  # Godot prints its own banner before the JSON line, so keep only the JSON.
  raw="$(grep -m1 '^{' "$tmp" || true)"
  rm -f "$tmp"
  if [ -n "${DEMO_DEFECT_JSON_DIR:-}" ] && [ -n "$raw" ]; then
    mkdir -p "$DEMO_DEFECT_JSON_DIR"
    printf '%s\n' "$raw" \
      > "$DEMO_DEFECT_JSON_DIR/$(basename "$(dirname "$dir")")--$(basename "$dir").json"
  fi

  if [ -z "$raw" ]; then
    printf '%s\t%s' "$rc" "n/a"
    return 0
  fi
  status="$(printf '%s' "$raw" | jq -r '
    if ([.verdicts[] | select(.metric | startswith("expect:") | not)] | length) == 0
    then "n/a"
    else ([.verdicts[] | select(.pass | not) | "\(.metric) (uid\(.uid))"]
        + [.verdicts[] | select(.pass and (.warn // false)) | "\(.metric) (uid\(.uid)) [warn]"]
        + [.verdicts[] | select(env.DEMO_DEFECT_SHOW_EXCUSED == "1" and has("exempt") and (.stale_exempt | not))
          | "\(.metric) (uid\(.uid)) [excused] [warn]"])
      | if length == 0 then "clean" else join(", ") end
    end' 2>/dev/null || true)"
  [ -n "$status" ] || status="n/a"
  printf '%s\t%s' "$rc" "$status"
}
