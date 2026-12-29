#!/usr/bin/env bash
# Unit test for tools/ci/install-packages.sh, with stand-ins for sudo, dpkg-query and
# apt-get, so that nothing is installed.
#
#   1. packages already there are left alone, and with none left apt-get never runs
#   2. a good network: one try, then an install that does not go to the network
#   3. a download that hangs is stopped, and the next try gets it
#   4. lists that cannot be refreshed do not stop the download
#   5. downloads that never work fail the script, and nothing is installed
#   6. a failing install fails the script
#   7. no package named is a usage error
#
# No network, no root. Run by tools/check.sh's shell_tests check.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTALL="$(cd "$SCRIPT_DIR/../../ci" && pwd)/install-packages.sh"
FAILURES=0

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin"

cat > "$tmp/bin/sudo" <<'EOF'
#!/usr/bin/env bash
exec "$@"
EOF
cat > "$tmp/bin/dpkg-query" <<'EOF'
#!/usr/bin/env bash
case " $HAVE " in *" ${!#} "*) printf installed ;; *) exit 1 ;; esac
EOF
# Logs each call as "update", "fetch <packages>" or "install <packages>". The first
# $HANGS fetches hang; $FAILS names a call that fails.
cat > "$tmp/bin/apt-get" <<'EOF'
#!/usr/bin/env bash
call=install
names=()
for word in "$@"; do
  case "$word" in
    update) call=update ;;
    --download-only) call=fetch ;;
    install | -* | *=*) ;;
    *) names+=("$word") ;;
  esac
done
if [ "$call" = install ] && [[ " $* " != *" --no-download "* ]]; then
  call=install-from-network
fi
echo "$call ${names[*]:-}" >> "$LOG"
if [ "$call" = fetch ] && [ "$(grep -c '^fetch' "$LOG")" -le "${HANGS:-0}" ]; then
  exec sleep 30
fi
[ "$call" != "${FAILS:-none}" ]
EOF
chmod +x "$tmp"/bin/*

# expect <what> <exit code> <calls, comma-separated> <variables> -- <packages>
expect() {
  local what="$1" want_code="$2" want_calls="$3" code=0 calls
  shift 3
  local vars=()
  while [ "$1" != -- ]; do vars+=("$1"); shift; done
  shift
  : > "$tmp/log"
  env PATH="$tmp/bin:$PATH" LOG="$tmp/log" HAVE= INSTALL_TRY_SECONDS=1 "${vars[@]}" \
    "$INSTALL" "$@" > "$tmp/out" 2>&1 || code=$?
  calls="$(sed 's/ *$//' "$tmp/log" | paste -sd, -)"
  if [ "$code" = "$want_code" ] && [ "$calls" = "$want_calls" ]; then
    echo "ok: $what"
  else
    echo "FAIL: $what: exit $code (want $want_code), calls '$calls' (want '$want_calls')"
    cat "$tmp/out"
    FAILURES=$((FAILURES + 1))
  fi
}

expect "everything is there" 0 "" HAVE="xvfb ffmpeg" -- xvfb ffmpeg
expect "only the missing one is asked for" 0 "update,fetch ffmpeg,install ffmpeg" HAVE=xvfb -- xvfb ffmpeg
expect "both are missing" 0 "update,fetch xvfb ffmpeg,install xvfb ffmpeg" HAVE= -- xvfb ffmpeg
expect "a hung download is tried again" 0 "update,fetch ffmpeg,update,fetch ffmpeg,install ffmpeg" HANGS=1 -- ffmpeg
expect "old lists will do" 0 "update,fetch ffmpeg,install ffmpeg" FAILS=update -- ffmpeg
expect "it gives up in the end" 1 "update,fetch ffmpeg,update,fetch ffmpeg" FAILS=fetch INSTALL_TRIES=2 -- ffmpeg
expect "a failed install fails the step" 1 "update,fetch ffmpeg,install ffmpeg" FAILS=install -- ffmpeg
expect "no package named" 2 "" HAVE= --

if [ "$FAILURES" -gt 0 ]; then
  echo "$FAILURES case(s) failed"
  exit 1
fi
echo "All install-packages cases passed."
