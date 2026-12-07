#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$ROOT/build/mac"
APP_DIR="$BUILD_DIR/Sulekhanee.app"
OBJ_DIR="$BUILD_DIR/obj"

mkdir -p "$OBJ_DIR/arm64" "$OBJ_DIR/x86_64" \
         "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources/en.lproj" "$APP_DIR/Contents/Resources/docs"

echo "== Generating tables"
python3 "$ROOT/tools/gen_tables.py"

CXXFLAGS_COMMON="-std=c++17 -O2 -Wall -Wextra -I$ROOT/src/engine -I$ROOT/generated -I$ROOT/mac/src"

build_arch() {
    local ARCH="$1"
    local TARGET="${ARCH}-apple-macos12.0"
    local AOBJ="$OBJ_DIR/$ARCH"
    echo "== Building $ARCH"

    clang++ -arch "$ARCH" -mmacosx-version-min=12.0 $CXXFLAGS_COMMON -c "$ROOT/src/engine/engine.cpp" -o "$AOBJ/engine.o"
    clang++ -arch "$ARCH" -mmacosx-version-min=12.0 $CXXFLAGS_COMMON -c "$ROOT/src/engine/customkeys.cpp" -o "$AOBJ/customkeys.o"
    clang++ -arch "$ARCH" -mmacosx-version-min=12.0 $CXXFLAGS_COMMON -fobjc-arc -c "$ROOT/mac/src/SulekhaneeBridge.mm" -o "$AOBJ/SulekhaneeBridge.o"

    swiftc -O -target "$TARGET" \
        -import-objc-header "$ROOT/mac/src/SulekhaneeBridge.h" \
        "$ROOT/mac/src/SettingsWindowController.swift" \
        "$ROOT/mac/src/SulekhaneeInputController.swift" \
        "$ROOT/mac/src/AppDelegate.swift" \
        "$AOBJ/SulekhaneeBridge.o" \
        "$AOBJ/engine.o" \
        "$AOBJ/customkeys.o" \
        -framework Cocoa \
        -framework InputMethodKit \
        -framework Carbon \
        -lc++ \
        -o "$AOBJ/Sulekhanee"
}

build_arch arm64
build_arch x86_64

echo "== Creating universal binary"
lipo -create "$OBJ_DIR/arm64/Sulekhanee" "$OBJ_DIR/x86_64/Sulekhanee" -output "$APP_DIR/Contents/MacOS/Sulekhanee"

echo "== Running macOS bridge tests"
clang++ $CXXFLAGS_COMMON -fobjc-arc \
    "$ROOT/mac/tests/mac_bridge_test.mm" \
    "$OBJ_DIR/arm64/SulekhaneeBridge.o" "$OBJ_DIR/arm64/engine.o" "$OBJ_DIR/arm64/customkeys.o" \
    -framework Carbon -o "$BUILD_DIR/mac_bridge_test"
"$BUILD_DIR/mac_bridge_test"

echo "== Assembling Sulekhanee.app bundle"
cp "$ROOT/mac/Info.plist" "$APP_DIR/Contents/Info.plist"
cp "$ROOT/mac/Resources/en.lproj/InfoPlist.strings" "$APP_DIR/Contents/Resources/en.lproj/InfoPlist.strings"
cp "$ROOT/docs/KEYBOARDS.html" "$APP_DIR/Contents/Resources/docs/KEYBOARDS.html"
cp "$ROOT/docs/USER_MANUAL.html" "$APP_DIR/Contents/Resources/docs/USER_MANUAL.html"

SIGN_ID="${CODESIGN_IDENTITY:--}"
if [ "$SIGN_ID" = "-" ]; then
    codesign --force --deep --sign - "$APP_DIR"
else
    codesign --force --deep --options runtime --timestamp --sign "$SIGN_ID" "$APP_DIR"
fi

echo "== Built universal bundle: $APP_DIR"
