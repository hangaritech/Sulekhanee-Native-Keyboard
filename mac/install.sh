#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_SRC="$ROOT/build/mac/Sulekhanee.app"
DEST_DIR="$HOME/Library/Input Methods"
DEST_APP="$DEST_DIR/Sulekhanee.app"
EDITOR_SRC="$ROOT/build/mac/Sulekhanee Editor.app"
EDITOR_DEST="$HOME/Applications/Sulekhanee Editor.app"

if [ ! -d "$APP_SRC" ] || [ ! -d "$EDITOR_SRC" ]; then
    "$ROOT/mac/build.sh"
fi

mkdir -p "$DEST_DIR"
pkill -x Sulekhanee 2>/dev/null || true
rm -rf "$DEST_APP"
cp -R "$APP_SRC" "$DEST_APP"

mkdir -p "$HOME/Applications"
rm -rf "$EDITOR_DEST"
cp -R "$EDITOR_SRC" "$EDITOR_DEST"

swift -e 'import Carbon; import Foundation; let url = URL(fileURLWithPath: NSHomeDirectory() + "/Library/Input Methods/Sulekhanee.app") as CFURL; let err = TISRegisterInputSource(url); if err != 0 { fputs("TISRegisterInputSource failed: \(err)\n", stderr); exit(1) }'

echo "Installed and registered: $DEST_APP"
echo "Installed: $EDITOR_DEST"
echo "Open System Settings -> Keyboard -> Input Sources -> Edit... -> '+' -> search 'Sulekhanee'."
