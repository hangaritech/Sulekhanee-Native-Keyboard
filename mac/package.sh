#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION=$(python3 -c "import sys; sys.path.insert(0, '$ROOT/tools'); import languages; print(languages.VERSION)")
BUILD_DIR="$ROOT/build/mac"
APP_DIR="$BUILD_DIR/Sulekhanee.app"
PKG_ROOT="$BUILD_DIR/pkg_root"
PKG_RES="$BUILD_DIR/pkg_res"
COMPONENT_PKG="$BUILD_DIR/Sulekhanee-component.pkg"
FINAL_PKG="$BUILD_DIR/Sulekhanee-${VERSION}-macOS.pkg"
DMG_STAGING="$BUILD_DIR/dmg_staging"
FINAL_DMG="$BUILD_DIR/Sulekhanee-${VERSION}-macOS.dmg"

if [ ! -d "$APP_DIR" ]; then
    "$ROOT/mac/build.sh"
fi

chmod +x "$ROOT/mac/installer/scripts/postinstall"

rm -rf "$PKG_ROOT" "$PKG_RES" "$DMG_STAGING" "$COMPONENT_PKG" "$FINAL_PKG" "$FINAL_DMG"
mkdir -p "$PKG_ROOT/Library/Input Methods" "$PKG_RES" "$DMG_STAGING"

cp -R "$APP_DIR" "$PKG_ROOT/Library/Input Methods/Sulekhanee.app"
cp "$ROOT/mac/installer/welcome.txt" "$PKG_RES/welcome.txt"
cp "$ROOT/LICENSE" "$PKG_RES/LICENSE"

echo "== Building component package"
pkgbuild \
    --root "$PKG_ROOT" \
    --scripts "$ROOT/mac/installer/scripts" \
    --identifier "org.computeraccess.inputmethod.Sulekhanee.pkg" \
    --version "$VERSION" \
    --install-location "/" \
    "$COMPONENT_PKG"

echo "== Building product installer (.pkg)"
if [ -n "${INSTALLER_IDENTITY:-}" ]; then
    productbuild \
        --distribution "$ROOT/mac/installer/distribution.xml" \
        --resources "$PKG_RES" \
        --package-path "$BUILD_DIR" \
        --sign "$INSTALLER_IDENTITY" \
        "$FINAL_PKG"
else
    productbuild \
        --distribution "$ROOT/mac/installer/distribution.xml" \
        --resources "$PKG_RES" \
        --package-path "$BUILD_DIR" \
        "$FINAL_PKG"
fi

echo "== Building disk image (.dmg)"
cp "$FINAL_PKG" "$DMG_STAGING/Install Sulekhanee ${VERSION}.pkg"
cp "$ROOT/mac/README.md" "$DMG_STAGING/ReadMe.md"
hdiutil create \
    -volname "Sulekhanee ${VERSION}" \
    -srcfolder "$DMG_STAGING" \
    -ov \
    -format UDZO \
    "$FINAL_DMG"

echo "== Created:"
echo "   $FINAL_PKG"
echo "   $FINAL_DMG"
