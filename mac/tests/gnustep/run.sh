#!/usr/bin/env bash
# Tests the macOS code on Linux, without a Mac: the keyboard's bridge, the editor's core and
# Sulekhanee Editor itself (its self-test, in a window on a virtual screen).
# Needs: clang libgnustep-gui-dev gnustep-make gobjc++ gnustep-back0.30-cairo xvfb python3
# (Ubuntu 24.04 names). The real build and the same tests run on macOS in mac/build.sh.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
OUT="$ROOT/build/gnustep"
HERE="$ROOT/mac/tests/gnustep"
mkdir -p "$OUT/include"
python3 "$ROOT/tools/gen_tables.py" >/dev/null

# clang finds GNU's Objective-C headers and library here
OBJC_DIR="$(dirname "$(find /usr/lib/gcc -name objc.h | sort -V | tail -1)")"
ln -sfn "$OBJC_DIR" "$OUT/include/objc"
GCC_DIR="$(dirname "$(dirname "$OBJC_DIR")")"

CXX=(clang++ -std=c++17 -O1 -g -Wall -Wextra -I"$ROOT/src/engine" -I"$ROOT/generated" -I"$ROOT/mac/src" -I"$HERE")
for f in engine/engine engine/customkeys editor/docx editor/legacy editor/legacy_more editor/textfile; do
    "${CXX[@]}" -c "$ROOT/src/$f.cpp" -o "$OUT/$(basename "$f").o"
done
"${CXX[@]}" -Wno-deprecated -x c++ -c "$ROOT/mac/src/SulekhaneeBridge.mm" -o "$OUT/bridge.o"

"${CXX[@]}" "$ROOT/mac/tests/editor_core_test.cpp" -o "$OUT/editor_core_test"
"$OUT/editor_core_test"
"${CXX[@]}" -Wno-deprecated -x c++ "$ROOT/mac/tests/mac_bridge_test.mm" -x none \
    "$OUT/bridge.o" "$OUT/engine.o" "$OUT/customkeys.o" -o "$OUT/mac_bridge_test"
"$OUT/mac_bridge_test"

OBJC=($(gnustep-config --objc-flags) -I"$OUT/include" -Wno-import -Wno-deprecated-declarations)
clang "${OBJC[@]}" -I"$HERE" -c "$HERE/compat.m" -o "$OUT/compat.o"
"${CXX[@]}" "${OBJC[@]}" -include "$HERE/compat.h" -c "$ROOT/mac/editor/SulekhaneeEditor.mm" -o "$OUT/SulekhaneeEditor.o"
clang++ "$OUT"/{SulekhaneeEditor,compat,bridge,engine,customkeys,docx,legacy,legacy_more,textfile}.o \
    -L"$GCC_DIR" $(gnustep-config --gui-libs) -o "$OUT/SulekhaneeEditor"
[ "${1:-}" = "--build-only" ] || xvfb-run -a "$OUT/SulekhaneeEditor" --selftest
