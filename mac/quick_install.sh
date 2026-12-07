#!/usr/bin/env bash
set -euo pipefail

REPO="hangaritech/Sulekhanee"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "== Sulekhanee Native Keyboard — macOS Installer"

# Try downloading the latest macOS .pkg from GitHub Releases first.
PKG_URL=$(curl -fsSL "https://api.github.com/repos/$REPO/releases/latest" 2>/dev/null \
    | python3 -c "import json,sys; d=json.load(sys.stdin); print(next((a['browser_download_url'] for a in d.get('assets',[]) if a['name'].endswith('-macOS.pkg')), ''))" 2>/dev/null || true)

if [ -n "$PKG_URL" ]; then
    echo "== Downloading $PKG_URL"
    PKG_FILE="$TMP_DIR/Sulekhanee-macOS.pkg"
    curl -fsSL "$PKG_URL" -o "$PKG_FILE"
    xattr -dr com.apple.quarantine "$PKG_FILE" 2>/dev/null || true
    echo "== Installing (administrator password may be requested)..."
    sudo installer -pkg "$PKG_FILE" -target /
else
    echo "== No prebuilt macOS release found; building from source..."
    git clone --depth 1 "https://github.com/${REPO}.git" "$TMP_DIR/repo"
    "$TMP_DIR/repo/mac/build.sh"
    "$TMP_DIR/repo/mac/install.sh"
fi

echo ""
echo "Done! Open System Settings -> Keyboard -> Input Sources -> Edit... -> '+' and search 'Sulekhanee'."
