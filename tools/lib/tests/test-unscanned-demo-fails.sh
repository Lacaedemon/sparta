#!/usr/bin/env bash
# Unit test for tools/check.sh's demo_defects check: a clip that was not judged must not read
# as a pass. Run against a throwaway git repo with a stand-in for Godot.
#
#   1. a clip whose dump and verdicts pass: PASS
#   2. its state dump fails: FAIL, with the end of the dump's own output
#   3. the analyzer finds no usable dump, a malformed declaration, or a defect: FAIL
#   4. the same for a replay judged through its sidecar, and for one that runs out of time
#
# No network, no real Godot. Run by tools/check.sh's shell_tests check.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
FAILURES=0
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

ok() { echo "ok: $1"; }
fail() { echo "FAIL: $1"; FAILURES=$((FAILURES + 1)); }
has() { case "$2" in *"$3"*) ok "$1" ;; *) fail "$1: no '$3' in: $2" ;; esac; }
lacks() { case "$2" in *"$3"*) fail "$1: found '$3' in: $2" ;; *) ok "$1" ;; esac; }

# The stand-in: it answers --version, imports, and ends the dump and the analyzer as told.
cat > "$tmp/godot" <<'GODOT'
#!/usr/bin/env bash
case "$*" in
  *--version*) echo "4.7.stable.official.stand-in" ;;
  *analyze_transcript.gd*) exit "${ANALYZER_EXIT:-0}" ;;
  *DemoInputRecorder.tscn*|*DemoRunner.tscn*)
    echo "the recorder's last words"
    sleep "${DUMP_TAKES:-0}"
    exit "${DUMP_EXIT:-0}" ;;
esac
GODOT
chmod +x "$tmp/godot"

repo="$tmp/repo"
mkdir -p "$repo/demos/inputs"
cp -r "$REPO_ROOT/tools" "$repo/tools"
cp "$REPO_ROOT/project.godot" "$repo/project.godot"
git -C "$repo" init -q -b main
git -C "$repo" config user.email t@example.com
git -C "$repo" config user.name t
git -C "$repo" add -A
git -C "$repo" commit -qm seed

# run <name=value>... -- runs the check with those set; sets $status and $said
run() {
  status=0
  said="$(env GODOT_BIN="$tmp/godot" SPARTA_CHECK_COMMENTS_BASE=main "$@" \
    bash "$repo/tools/check.sh" demo_defects 2>&1)" || status=$?
}
passes() { if [ "$status" -eq 0 ]; then ok "$1"; else fail "$1 (exit $status): $said"; fi; }
fails() { if [ "$status" -ne 0 ]; then ok "$1"; else fail "$1: $said"; fi; }

# each_way <what> <clip> -- the verdicts for the one clip on the branch
each_way() {
  run
  passes "$1: a clean scan passes"
  has "$1: a clean scan says PASS" "$said" "PASS"
  run DUMP_EXIT=1
  fails "$1: a failed dump fails the check"
  has "$1: a failed dump names the clip" "$said" "State dump failed"
  has "$1: a failed dump shows its output" "$said" "the recorder's last words"
  lacks "$1: a failed dump is no pass" "$said" "PASS"
  run ANALYZER_EXIT=2
  fails "$1: no usable dump fails the check"
  has "$1: no usable dump says so" "$said" "No usable state dump for $2"
  run ANALYZER_EXIT=3
  fails "$1: a malformed declaration fails the check"
  has "$1: a malformed declaration says so" "$said" "Malformed expect/defect_exemptions block"
  run ANALYZER_EXIT=1
  fails "$1: a defect fails the check"
  has "$1: a defect says so" "$said" "Defect scan failed for $2"
}

git -C "$repo" checkout -q -b input
printf '{"seed":"1","state":[8]}\n' > "$repo/demos/inputs/clip.json"
git -C "$repo" add -A
git -C "$repo" commit -qm input
each_way "an input script" "demos/inputs/clip.json"

git -C "$repo" checkout -q -b sidecar main
mkdir -p "$repo/demos"   # the branch before held its only file
printf '{}\n' > "$repo/demos/clip.json"
printf '{"expect":[]}\n' > "$repo/demos/clip.defects.json"
git -C "$repo" add -A
git -C "$repo" commit -qm sidecar
each_way "a replay" "demos/clip.json"
if command -v timeout >/dev/null 2>&1; then
  run DUMP_TAKES=5 SPARTA_DUMP_STATE_TIMEOUT=1
  fails "a replay that runs out of time fails the check"
  has "a replay that runs out of time says so" "$said" "timed out after 1s"
fi

if [ "$FAILURES" -gt 0 ]; then
  echo "$FAILURES failure(s)"
  exit 1
fi
echo "All unscanned-demo tests passed."
