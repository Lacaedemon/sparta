#!/usr/bin/env bash
# tools/ci/install-export-templates.sh -- fetch the export templates of the Godot that is installed,
# and put them where it looks for them on Linux. Godot exports a game only with those of its own version.
set -euo pipefail

GODOT_BIN="${GODOT_BIN:-godot}"
# shellcheck source=../lib/isolated-user-dir.sh
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../lib/isolated-user-dir.sh"

# Derive the version from the editor itself rather than a hard-coded value: Godot's first stable of a
# minor reports "4.7.stable" (no ".0") and is tagged "4.7-stable", while a patch is "4.7.1.stable" /
# "4.7.1-stable".
VER="$(run_in_isolated_user_dir "$GODOT_BIN" --version | sed 's/\.official.*//')"
TAG="${VER%.stable}-stable"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
echo "Installing export templates for $VER (tag $TAG)"
curl -fsSL -o "$WORK/templates.tpz" \
  "https://github.com/godotengine/godot-builds/releases/download/${TAG}/Godot_v${TAG}_export_templates.tpz"
unzip -q "$WORK/templates.tpz" -d "$WORK"
DEST="${XDG_DATA_HOME:-$HOME/.local/share}/godot/export_templates/${VER}"
mkdir -p "$DEST"
mv "$WORK"/templates/* "$DEST/"
