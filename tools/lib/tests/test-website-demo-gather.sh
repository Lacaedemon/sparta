#!/usr/bin/env bash
# Unit test for how .github/workflows/publish-site.yml records and gathers the site's clips:
#
#   website/tools/record-demos.sh, with stub godot and ffmpeg
#     1. SPARTA_RECORD_CLIPS records only the clips it names; unset records them all
#     2. a misspelt name fails and records nothing
#     3. a clip that fails to record, encode or finish in time fails the run, leaves no
#        part of itself, and does not stop the clips after it
#   tools/ci/website-demo-gather.sh
#     4. missing: a clip with no video, no poster or an empty file is missing
#     5. fill: copies only missing catalog clips, keeps the fresh ones, names both lists
#     6. fill: an absent live folder leaves the gap, named
#     7. usage errors exit 2
#
# No network, no Godot. Run by tools/check.sh's shell_tests check.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
GATHER="$REPO_ROOT/tools/ci/website-demo-gather.sh"
FAILURES=0

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

pass() { echo "ok: $1"; }
fail() { echo "FAIL: $1"; FAILURES=$((FAILURES + 1)); }
check() {
  local label="$1" want="$2" got="$3"
  if [ "$got" = "$want" ]; then pass "$label"; else fail "$label: want '$want', got '$got'"; fi
}
files() { (cd "$1" && find . -type f | sed 's|^\./||' | LC_ALL=C sort | paste -sd' ' -); }

# A project with this repo's recorder and libraries, and a three-clip catalog.
project="$tmp/project"
mkdir -p "$project/website/tools" "$project/tools" "$tmp/bin"
cp "$REPO_ROOT/website/tools/record-demos.sh" "$project/website/tools/"
cp -R "$REPO_ROOT/tools/lib" "$project/tools/lib"
cat > "$project/website/tools/demo-catalog.sh" <<'EOF'
DEMOS=(
  "one|demos/one.json|30|60|640|input"
  "two|demos/two.json|30|60|640|input"
  "three|demos/three.json|30|60|640|replay"
)
EOF

# --- record-demos.sh ---------------------------------------------------------
# The stub Godot writes the file after --write-movie, and the stub ffmpeg writes its last
# argument. For the clip FAIL_CLIP names, FAIL_HOW picks what goes wrong: Godot crashes,
# hangs or writes no movie, or ffmpeg fails after writing part of the clip.
cat > "$tmp/bin/godot" <<'EOF'
#!/usr/bin/env bash
while [ "$#" -gt 0 ]; do
  if [ "$1" = --write-movie ]; then
    case "$2" in */"${FAIL_CLIP:-none}".avi)
      case "$FAIL_HOW" in crash) exit 3 ;; hang) sleep 30 ;; empty) exit 0 ;; esac ;;
    esac
    echo movie > "$2"
  fi
  shift
done
EOF
cat > "$tmp/bin/ffmpeg" <<'EOF'
#!/usr/bin/env bash
for out in "$@"; do :; done
echo encoded > "$out"
if [ "${FAIL_HOW:-}" = encode ]; then
  case "$out" in */"${FAIL_CLIP:-none}".mp4) exit 1 ;; esac
fi
EOF
chmod +x "$tmp/bin/godot" "$tmp/bin/ffmpeg"
# The short time limit of the hang case is for the clip that hangs. On a busy machine a
# clip that works can take longer than that to start, so every other command gets two minutes.
REAL_TIMEOUT="$(command -v timeout || command -v gtimeout || true)"
export REAL_TIMEOUT
if [ -n "$REAL_TIMEOUT" ]; then
  cat > "$tmp/bin/timeout" <<'EOF'
#!/usr/bin/env bash
# Called as: timeout -k <grace> <seconds> <command...>
case "$*" in
  *"/${FAIL_CLIP:-none}.avi"*) ;;
  *) set -- "$1" "$2" 120 "${@:4}" ;;
esac
exec "$REAL_TIMEOUT" "$@"
EOF
  chmod +x "$tmp/bin/timeout"
fi

# DISPLAY is set so the recorder does not look for xvfb-run.
record() {
  rm -rf "$tmp/out"
  PATH="$tmp/bin:$PATH" DISPLAY=:0 GODOT_BIN=godot PROJECT_ROOT="$project" \
    "$project/website/tools/record-demos.sh" "$tmp/out" > "$tmp/record.log" 2>&1
}

rc=0; SPARTA_RECORD_CLIPS="one,three" record || rc=$?
check "narrowed recording succeeds" 0 "$rc"
check "narrowed recording holds only the named clips" \
  "one.jpg one.mp4 three.jpg three.mp4" "$(files "$tmp/out")"
case "$(cat "$tmp/record.log")" in
  *"wrote 2 demo clip(s)"*) pass "the closing count is the clips recorded" ;;
  *) fail "wrong closing count: $(tail -n 1 "$tmp/record.log")" ;;
esac

rc=0; record || rc=$?
check "unset records the whole catalog" "0 one.jpg one.mp4 three.jpg three.mp4 two.jpg two.mp4" \
  "$rc $(files "$tmp/out")"

rc=0; SPARTA_RECORD_CLIPS="one,typo" record || rc=$?
check "a misspelt clip fails" 1 "$rc"
check "a misspelt clip records nothing" absent "$([ -e "$tmp/out" ] && echo present || echo absent)"
case "$(cat "$tmp/record.log")" in
  *"SPARTA_RECORD_CLIPS names clips not in"*typo*) pass "the error names the recorder's setting" ;;
  *) fail "wrong error: $(cat "$tmp/record.log")" ;;
esac

for how in crash hang empty encode; do
  rc=0; FAIL_CLIP=two FAIL_HOW="$how" SPARTA_RECORD_DEMO_TIMEOUT=2 record || rc=$?
  check "$how: the run fails and keeps the other clips" \
    "1 one.jpg one.mp4 three.jpg three.mp4" "$rc $(files "$tmp/out")"
  case "$(cat "$tmp/record.log")" in
    *"1 clip(s) failed: two"*) pass "$how: the failed clip is named" ;;
    *) fail "$how: failed clip not named: $(tail -n 2 "$tmp/record.log")" ;;
  esac
done

# --- website-demo-gather.sh --------------------------------------------------
media="$tmp/media"
live="$tmp/live"
mk_clip() { mkdir -p "$1"; echo "$3" > "$1/$2.mp4"; echo "$3" > "$1/$2.jpg"; }

mk_clip "$media" one new; mk_clip "$media" two new; mk_clip "$media" three new
check "nothing missing prints nothing" "" "$("$GATHER" missing "$project" "$media")"
rm "$media/one.mp4"
rm "$media/two.jpg"
check "no video or no poster is missing" "one,two" "$("$GATHER" missing "$project" "$media")"
mk_clip "$media" one new; mk_clip "$media" two new
: > "$media/three.mp4"
check "an empty video is missing" "three" "$("$GATHER" missing "$project" "$media")"
check "an absent folder misses every clip" "one,two,three" \
  "$("$GATHER" missing "$project" "$tmp/nowhere")"

# one is fresh; two is on the live site; three is there without its poster; gone left
# the catalog.
rm -rf "$media"
mk_clip "$media" one new
mk_clip "$live" one old; mk_clip "$live" two old; mk_clip "$live" gone old
echo old > "$live/three.mp4"
: > "$tmp/out.md"
"$GATHER" fill "$project" "$media" "$live" "$tmp/out.md"
check "fill copies only missing catalog clips" "one.jpg one.mp4 two.jpg two.mp4" "$(files "$media")"
check "fill keeps the fresh clip" new "$(cat "$media/one.mp4")"
check "fill takes the live clip" old "$(cat "$media/two.mp4")"
check "fill names both lists" \
  "- Kept as they were on the site (1): two|- Missing from the site (1): three" \
  "$(grep '^- ' "$tmp/out.md" | paste -sd'|' -)"

rm -rf "$media"
: > "$tmp/out.md"
"$GATHER" fill "$project" "$media" "$tmp/nowhere" "$tmp/out.md"
check "no live folder: every clip is named missing" \
  "- Missing from the site (3): one, two, three" "$(grep '^- ' "$tmp/out.md")"

for args in "" "missing $project" "fill $project $media $live" "bogus a b" \
    "missing $tmp/nowhere $media"; do
  rc=0
  # shellcheck disable=SC2086
  "$GATHER" $args >/dev/null 2>&1 || rc=$?
  check "usage error exits 2 ($args)" 2 "$rc"
done

if [ "$FAILURES" -ne 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all passed"
