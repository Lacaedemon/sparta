#!/usr/bin/env bash
# Install Ubuntu packages on a CI runner without letting one stalled download use up
# the whole step.
#
# apt waits a long time on a connection that has gone quiet: one fetch of ffmpeg's
# libraries sat for 122 seconds on a single file, and a five-minute step ran out. So:
#
#   - packages the runner already has are not touched, and recommended extras are left out;
#   - a connection that sends nothing for a few seconds is dropped, and the file asked
#     for again (from the runner's next mirror, where it lists more than one);
#   - the downloads run apart from the install, each try with a time limit. A new try goes
#     on from the files, and the parts of files, that the last one left;
#   - the install itself then needs no network and is never cut off halfway.
#
# Usage: tools/ci/install-packages.sh <package>...
#
# Environment:
#   INSTALL_TRIES         tries at the downloads (default 3)
#   INSTALL_TRY_SECONDS   seconds each try may take (default 90)
#   INSTALL_LIST_SECONDS  seconds refreshing the package lists may take, each try (default 30)
#   INSTALL_QUIET_SECONDS seconds without data before a connection is dropped (default 10)
#
# With the defaults the downloads end within 6 minutes, whatever the network does; give
# the workflow step 2 more for the install.
#
# Exit: 0 installed (or nothing to install), 1 the downloads or the install failed, 2 usage.
set -euo pipefail

if [ "$#" -eq 0 ]; then
  echo "usage: $0 <package>..." >&2
  exit 2
fi

TRIES="${INSTALL_TRIES:-3}"
TRY_SECONDS="${INSTALL_TRY_SECONDS:-90}"
LIST_SECONDS="${INSTALL_LIST_SECONDS:-30}"
QUIET_SECONDS="${INSTALL_QUIET_SECONDS:-10}"

WANTED=()
for package in "$@"; do
  # dpkg-query fails for a package it has never heard of; that one is wanted too.
  state="$(dpkg-query -W -f='${db:Status-Status}' "$package" 2>/dev/null || true)"
  if [ "$state" = "installed" ]; then
    echo "$package is already installed."
  else
    WANTED+=("$package")
  fi
done
if [ "${#WANTED[@]}" -eq 0 ]; then
  exit 0
fi

NETWORK=(-o "Acquire::http::Timeout=$QUIET_SECONDS" -o "Acquire::https::Timeout=$QUIET_SECONDS"
  -o Acquire::Retries=5)
INSTALL=(install -y --no-install-recommends)

# `timeout` runs under sudo, or it could not stop apt-get, which runs as root.
fetched=false
for try in $(seq "$TRIES"); do
  echo "Downloading ${WANTED[*]}: try $try of $TRIES"
  # Old lists may still do, so a failure here is only worth a line in the log.
  sudo timeout "$LIST_SECONDS" apt-get "${NETWORK[@]}" update \
    || echo "The package lists were not refreshed; going on with those there are."
  if sudo timeout "$TRY_SECONDS" apt-get "${NETWORK[@]}" "${INSTALL[@]}" --download-only "${WANTED[@]}"; then
    fetched=true
    break
  fi
  echo "::warning::Try $try of $TRIES at downloading ${WANTED[*]} failed or took over $TRY_SECONDS seconds."
done
if [ "$fetched" != true ]; then
  echo "::error::Could not download ${WANTED[*]} in $TRIES tries." >&2
  exit 1
fi

sudo apt-get "${INSTALL[@]}" --no-download "${WANTED[@]}"
