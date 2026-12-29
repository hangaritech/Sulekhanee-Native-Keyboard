#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$ROOT/build/mac"
APP_DIR="$BUILD_DIR/Sulekhanee.app"
EDITOR_DIR="$BUILD_DIR/Sulekhanee Editor.app"
OBJ_DIR="$BUILD_DIR/obj"

mkdir -p "$OBJ_DIR/arm64" "$OBJ_DIR/x86_64" \
         "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources/en.lproj" "$APP_DIR/Contents/Resources/docs" \
         "$EDITOR_DIR/Contents/MacOS" "$EDITOR_DIR/Contents/Resources/docs"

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

    # Sulekhanee Editor: the converters, encodings and .docx writer of the Windows editor,
    # with a macOS window (memory managed by hand, so without -fobjc-arc)
    local EDITOR_OBJS=()
    for f in docx legacy legacy_more textfile; do
        clang++ -arch "$ARCH" -mmacosx-version-min=12.0 $CXXFLAGS_COMMON -c "$ROOT/src/editor/$f.cpp" -o "$AOBJ/$f.o"
        EDITOR_OBJS+=("$AOBJ/$f.o")
    done
    clang++ -arch "$ARCH" -mmacosx-version-min=12.0 $CXXFLAGS_COMMON -Wno-deprecated-declarations \
        -c "$ROOT/mac/editor/SulekhaneeEditor.mm" -o "$AOBJ/SulekhaneeEditorMain.o"
    clang++ -arch "$ARCH" -mmacosx-version-min=12.0 \
        "$AOBJ/SulekhaneeEditorMain.o" "${EDITOR_OBJS[@]}" \
        "$AOBJ/SulekhaneeBridge.o" "$AOBJ/engine.o" "$AOBJ/customkeys.o" \
        -framework Cocoa -framework Carbon -o "$AOBJ/SulekhaneeEditor"
}

build_arch arm64
build_arch x86_64

echo "== Creating universal binary"
lipo -create "$OBJ_DIR/arm64/Sulekhanee" "$OBJ_DIR/x86_64/Sulekhanee" -output "$APP_DIR/Contents/MacOS/Sulekhanee"
lipo -create "$OBJ_DIR/arm64/SulekhaneeEditor" "$OBJ_DIR/x86_64/SulekhaneeEditor" -output "$EDITOR_DIR/Contents/MacOS/SulekhaneeEditor"

echo "== Running macOS bridge tests"
clang++ $CXXFLAGS_COMMON -fobjc-arc \
    "$ROOT/mac/tests/mac_bridge_test.mm" \
    "$OBJ_DIR/arm64/SulekhaneeBridge.o" "$OBJ_DIR/arm64/engine.o" "$OBJ_DIR/arm64/customkeys.o" \
    -framework Carbon -o "$BUILD_DIR/mac_bridge_test"
"$BUILD_DIR/mac_bridge_test"
clang++ $CXXFLAGS_COMMON "$ROOT/mac/tests/editor_core_test.cpp" -o "$BUILD_DIR/editor_core_test"
"$BUILD_DIR/editor_core_test"

echo "== Assembling Sulekhanee.app bundle"
cp "$ROOT/mac/Info.plist" "$APP_DIR/Contents/Info.plist"
cp "$ROOT/mac/Resources/en.lproj/InfoPlist.strings" "$APP_DIR/Contents/Resources/en.lproj/InfoPlist.strings"
cp "$ROOT/docs/KEYBOARDS.html" "$APP_DIR/Contents/Resources/docs/KEYBOARDS.html"
cp "$ROOT/docs/USER_MANUAL.html" "$APP_DIR/Contents/Resources/docs/USER_MANUAL.html"

echo "== Assembling Sulekhanee Editor.app bundle"
cp "$ROOT/mac/editor/Info.plist" "$EDITOR_DIR/Contents/Info.plist"
cp "$ROOT/docs/KEYBOARDS.html" "$ROOT/docs/USER_MANUAL.html" "$ROOT/mac/docs/EDITOR_MAC.html" "$EDITOR_DIR/Contents/Resources/docs/"

SIGN_ID="${CODESIGN_IDENTITY:--}"
if [ "$SIGN_ID" = "-" ]; then
    codesign --force --deep --sign - "$APP_DIR"
    codesign --force --deep --sign - "$EDITOR_DIR"
else
    codesign --force --deep --options runtime --timestamp --sign "$SIGN_ID" "$APP_DIR"
    codesign --force --deep --options runtime --timestamp --sign "$SIGN_ID" "$EDITOR_DIR"
fi

echo "== Running the Sulekhanee Editor self-test"
"$EDITOR_DIR/Contents/MacOS/SulekhaneeEditor" --selftest

echo "== Built universal bundles: $APP_DIR"
echo "                            $EDITOR_DIR"
