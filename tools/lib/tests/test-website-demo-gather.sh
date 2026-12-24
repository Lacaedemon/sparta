#!/usr/bin/env bash
# Unit test for how .github/workflows/publish-site.yml records and gathers the site's clips:
#
#   website/tools/record-demos.sh, with stub godot and ffmpeg
#     1. SPARTA_RECORD_CLIPS records only the clips it names; unset records them all
#     2. a misspelt name fails and records nothing
#     3. a run that fails part-way leaves its finished clips, and no part of the failed one
#   tools/ci/website-demo-gather.sh
#     4. missing: a clip with no video, no poster or an empty file is missing
#     5. fill: copies only missing catalog clips, keeps the fresh ones, names both lists
#     6. fill: an absent earlier folder leaves the gap, named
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
# argument. ffmpeg fails after writing part of the clip FAIL_CLIP names.
cat > "$tmp/bin/godot" <<'EOF'
#!/usr/bin/env bash
while [ "$#" -gt 0 ]; do
  if [ "$1" = --write-movie ]; then echo movie > "$2"; fi
  shift
done
EOF
cat > "$tmp/bin/ffmpeg" <<'EOF'
#!/usr/bin/env bash
for out in "$@"; do :; done
echo encoded > "$out"
case "$out" in */"${FAIL_CLIP:-none}".mp4) exit 1 ;; esac
EOF
chmod +x "$tmp/bin/godot" "$tmp/bin/ffmpeg"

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

rc=0; FAIL_CLIP=two record || rc=$?
if [ "$rc" -ne 0 ]; then pass "a failed encode fails the run"; else fail "a failed encode passed"; fi
check "a failed run keeps only finished clips" "one.jpg one.mp4" "$(files "$tmp/out")"

# --- website-demo-gather.sh --------------------------------------------------
media="$tmp/media"
earlier="$tmp/earlier"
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

# one is fresh; two is in the earlier run; three is in neither; gone left the catalog.
rm -rf "$media"
mk_clip "$media" one new
mk_clip "$earlier" one old; mk_clip "$earlier" two old; mk_clip "$earlier" gone old
: > "$tmp/out.md"
"$GATHER" fill "$project" "$media" "$earlier" "$tmp/out.md"
check "fill copies only missing catalog clips" "one.jpg one.mp4 two.jpg two.mp4" "$(files "$media")"
check "fill keeps the fresh clip" new "$(cat "$media/one.mp4")"
check "fill takes the earlier clip" old "$(cat "$media/two.mp4")"
check "fill names both lists" \
  "- Kept from an earlier run (1): two|- Missing from the site (1): three" \
  "$(grep '^- ' "$tmp/out.md" | paste -sd'|' -)"

rm -rf "$media"
: > "$tmp/out.md"
"$GATHER" fill "$project" "$media" "$tmp/nowhere" "$tmp/out.md"
check "no earlier run: every clip is named missing" \
  "- Missing from the site (3): one, two, three" "$(grep '^- ' "$tmp/out.md")"

for args in "" "missing $project" "fill $project $media $earlier" "bogus a b" \
    "missing $tmp/nowhere $media"; do
  rc=0
  # shellcheck disable=SC2086
  "$GATHER" $args >/dev/null 2>&1 || rc=$?
  check "usage error exits 2 ($args)" 2 "$rc"
done

if [ "$FAILURES" -ne 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all passed"
