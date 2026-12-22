#!/usr/bin/env bash
# Unit test for tools/lib/isolated-user-dir.sh: a Godot run must never touch the
# player's real user folder.
#
#   1. a fake Godot that writes settings.cfg under APPDATA and XDG_DATA_HOME leaves the
#      real folder byte for byte as it was, and the scratch folder is gone afterwards
#   2. two runs at once get different folders
#   3. an EXIT trap the script already set still runs
#   4. run_in_isolated_user_dir isolates one command, removes its folder, keeps its status
#   5. every script that launches Godot isolates its user folder
#
# No Godot, no network. Run by tools/check.sh's shell_tests check.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
LIB="$REPO_ROOT/tools/lib/isolated-user-dir.sh"
FAILURES=0

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

ok() { echo "ok: $1"; }
fail() { echo "FAIL: $1"; FAILURES=$((FAILURES + 1)); }

# The player's real folders: both variables point at one folder holding a settings.cfg.
real="$tmp/real"
mkdir -p "$real/Godot/app_userdata/Sparta" "$real/godot/app_userdata/Sparta"
printf 'form_up_dist_default=3\n' > "$real/Godot/app_userdata/Sparta/settings.cfg"
printf 'form_up_dist_default=3\n' > "$real/godot/app_userdata/Sparta/settings.cfg"
snapshot() { find "$real" -type f -exec cksum {} + | sort; }
before="$(snapshot)"

# A fake Godot: writes where the real one would save Settings, and reports its folder.
cat > "$tmp/fake-godot" <<'EOF'
#!/usr/bin/env bash
for d in "$APPDATA/Godot/app_userdata/Sparta" "$XDG_DATA_HOME/godot/app_userdata/Sparta"; do
  mkdir -p "$d"
  printf 'form_up_dist_default=0\n' > "$d/settings.cfg"
done
echo "$APPDATA"
EOF
chmod +x "$tmp/fake-godot"

# 1. isolated run
folder="$(APPDATA="$real" XDG_DATA_HOME="$real" bash -c \
  ". '$LIB'; isolate_godot_user_dir; '$tmp/fake-godot'")"
if [ "$(snapshot)" = "$before" ]; then ok "real settings.cfg untouched"
else fail "real settings.cfg changed"; fi
if [ -n "$folder" ] && [ "$folder" != "$real" ] && [ ! -e "$folder" ]; then
  ok "scratch folder removed on exit"
else fail "scratch folder '$folder' left behind or equals the real one"; fi

# 2. concurrent runs
APPDATA="$real" XDG_DATA_HOME="$real" bash -c \
  ". '$LIB'; isolate_godot_user_dir; '$tmp/fake-godot'; sleep 1" > "$tmp/a.out" &
APPDATA="$real" XDG_DATA_HOME="$real" bash -c \
  ". '$LIB'; isolate_godot_user_dir; '$tmp/fake-godot'; sleep 1" > "$tmp/b.out" &
wait
if [ -s "$tmp/a.out" ] && ! cmp -s "$tmp/a.out" "$tmp/b.out" && [ "$(snapshot)" = "$before" ]; then
  ok "concurrent runs use different folders and leave the real one alone"
else fail "concurrent runs shared a folder or touched the real one"; fi

# 3. an earlier EXIT trap survives
out="$(APPDATA="$real" XDG_DATA_HOME="$real" bash -c \
  "trap 'echo earlier-trap-ran' EXIT; . '$LIB'; isolate_godot_user_dir; '$tmp/fake-godot'")"
case "$out" in
  *earlier-trap-ran*) ok "existing EXIT trap still runs" ;;
  *) fail "existing EXIT trap was replaced" ;;
esac
last="$(printf '%s\n' "$out" | head -n1)"
if [ ! -e "$last" ]; then ok "scratch folder removed alongside the earlier trap"
else fail "scratch folder '$last' left behind when an earlier trap existed"; fi

# An earlier trap whose command holds a single quote must survive too.
out="$(APPDATA="$real" XDG_DATA_HOME="$real" bash -c \
  "trap 'echo \"it'\"'\"'s tricky\"' EXIT;. '$LIB'; isolate_godot_user_dir; '$tmp/fake-godot'")"
case "$out" in
  *"it's tricky"*) ok "earlier trap with a single quote still runs" ;;
  *) fail "earlier trap with a single quote was lost" ;;
esac
last="$(printf '%s\n' "$out" | head -n1)"
if [ ! -e "$last" ]; then ok "scratch folder removed beside a quoted earlier trap"
else fail "scratch folder '$last' left behind beside a quoted earlier trap"; fi

# An earlier trap whose own text does not parse (an odd single quote) must not stop the
# folder's removal: the old rebuilt trap string failed to parse as a whole.
folder="$(APPDATA="$real" XDG_DATA_HOME="$real" bash -c \
  "trap 'echo it'\"'\"'s tricky' EXIT; . '$LIB'; isolate_godot_user_dir; echo \"\$APPDATA\"" \
  2>/dev/null || true)"
if [ -n "$folder" ] && [ ! -e "$folder" ]; then ok "folder removed beside an unparseable earlier trap"
else fail "folder '$folder' left behind beside an unparseable earlier trap"; fi

# 4. single-command wrapper
rc=0
folder="$(APPDATA="$real" XDG_DATA_HOME="$real" bash -c \
  ". '$LIB'; run_in_isolated_user_dir '$tmp/fake-godot'")" || rc=$?
if [ "$rc" -eq 0 ] && [ "$(snapshot)" = "$before" ] && [ ! -e "$folder" ]; then
  ok "run_in_isolated_user_dir leaves the real folder alone and cleans up"
else fail "run_in_isolated_user_dir touched the real folder or left its own"; fi
rc=0
APPDATA="$real" XDG_DATA_HOME="$real" bash -c \
  ". '$LIB'; run_in_isolated_user_dir bash -c 'exit 7'" || rc=$?
if [ "$rc" -eq 7 ]; then ok "run_in_isolated_user_dir returns the command's status"
else fail "run_in_isolated_user_dir returned $rc, wanted 7"; fi

# Other tools keep their per-user files under APPDATA; the helper pins them first.
out="$(APPDATA="$real" XDG_DATA_HOME="$real" PYTHONUSERBASE='' bash -c \
  ". '$LIB'; isolate_godot_user_dir; echo \"\$PYTHONUSERBASE\"")"
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*)
    if [ "$out" = "$real/Python" ]; then ok "PYTHONUSERBASE keeps the real location"
    else fail "PYTHONUSERBASE is '$out', wanted '$real/Python'"; fi
    out="$(APPDATA="$real" XDG_DATA_HOME="$real" GH_CONFIG_DIR='' XDG_CONFIG_HOME='' bash -c \
      ". '$LIB'; isolate_godot_user_dir; echo \"\$GH_CONFIG_DIR\"")"
    if [ "$out" = "$real/GitHub CLI" ]; then ok "GH_CONFIG_DIR keeps the real location"
    else fail "GH_CONFIG_DIR is '$out', wanted '$real/GitHub CLI'"; fi ;;
esac
# Off Windows nothing is pinned, even with APPDATA set (a nested call sees the outer one's).
out="$(APPDATA="$real" XDG_DATA_HOME="$real" PYTHONUSERBASE='' GH_CONFIG_DIR='' bash -c \
  "OSTYPE=linux-gnu; . '$LIB'; isolate_godot_user_dir; echo \"[\$PYTHONUSERBASE][\$GH_CONFIG_DIR]\"")"
if [ "$out" = "[][]" ]; then ok "nothing is pinned off Windows"
else fail "pinned variables set off Windows: $out"; fi

# An earlier trap that fails under set -e must not stop the folder's removal.
folder="$(APPDATA="$real" XDG_DATA_HOME="$real" bash -c \
  "set -e; trap 'false' EXIT; . '$LIB'; isolate_godot_user_dir; echo \"\$APPDATA\"" || true)"
if [ -n "$folder" ] && [ ! -e "$folder" ]; then ok "folder removed although an earlier trap fails"
else fail "folder '$folder' left behind by a failing earlier trap"; fi

# 5. every script that launches Godot isolates. godot-import-lock.sh only imports the
# project, which never starts the game's autoloads, and the library helpers are covered
# through the scripts that source them (demo-defect-metrics.sh isolates its own runs).
launchers=0
while IFS= read -r f; do
  grep -Eq '"\$(GODOT_BIN|\{GODOT_RUN\[@\]\})" +--|"\$godot" +--' "$f" || continue
  launchers=$((launchers + 1))
  if ! grep -Eq 'isolate_godot_user_dir|run_in_isolated_user_dir' "$f"; then
    fail "${f#"$REPO_ROOT"/} launches Godot without an isolated user folder"
  fi
  # A later `trap ... EXIT` would replace the folder's removal.
  call_line="$(grep -n '^[[:space:]]*isolate_godot_user_dir' "$f" | head -n1 | cut -d: -f1 || true)"
  if [ -n "$call_line" ] && tail -n +"$call_line" "$f" | grep -Eq '^[[:space:]]*trap .* EXIT'; then
    fail "${f#"$REPO_ROOT"/} sets an EXIT trap after isolate_godot_user_dir"
  fi
done < <(find "$REPO_ROOT/tools" "$REPO_ROOT/website/tools" -name '*.sh' \
  -not -path '*/tests/*' -not -name godot-import-lock.sh -not -name isolated-user-dir.sh)
if [ "$launchers" -ge 8 ]; then ok "checked $launchers Godot-launching scripts"
else fail "found only $launchers Godot-launching scripts; the scan pattern is stale"; fi

if [ "$FAILURES" -ne 0 ]; then
  echo "$FAILURES failure(s)"
  exit 1
fi
