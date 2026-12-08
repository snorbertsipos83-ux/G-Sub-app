#!/bin/bash
# G-Sub: a Chiaki Remote Play motor lefordítása iPhone-ra (arm64, eszköz).
# Kimenet: engine/out/lib/libchiaki_complete.a és engine/out/include
# Csak macOS-en fut (Xcode szükséges). A GitHub Actions ezt hívja.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
# A Chiaki motor iOS-re igazított változata (chiaki-ng alapú), rögzített verzióval.
ENGINE_REPO="https://github.com/ForWard-Technologies-LLC/Pylux"
ENGINE_SHA="ca87a49a12bab071948f565ca53ffdad790775d3"
TOOLCHAIN_URL="https://raw.githubusercontent.com/leetal/ios-cmake/4.5.0/ios.toolchain.cmake"

# GSUB_PLATFORM=SIMULATOR64 / SIMULATORARM64: szimulátoros változat (a képernyőképekhez).
PLATFORM="${GSUB_PLATFORM:-OS64}"
SRC="$HERE/src"
if [ "$PLATFORM" = "OS64" ]; then OUT="$HERE/out"; else OUT="$HERE/out-sim"; fi
BUILD="$SRC/ios/build-$PLATFORM"

if [ ! -d "$SRC/.git" ]; then
    rm -rf "$SRC"
    git init -q "$SRC"
    git -C "$SRC" remote add origin "$ENGINE_REPO"
    git -C "$SRC" fetch -q --depth 1 origin "$ENGINE_SHA"
    git -C "$SRC" checkout -q FETCH_HEAD
    # Csak a motorhoz szükséges almodulok.
    git -C "$SRC" submodule update --init --depth 1 \
        third-party/nanopb third-party/jerasure third-party/gf-complete third-party/curl
fi

# A motor CMake-je a gép típusától függően 12.0-ra vagy 13.0-ra állítja a minimális verziót;
# a toolchainnek ugyanezt kell kapnia, különben a fordító ütköző kapcsolók miatt leáll.
if [ "$(uname -m)" = "arm64" ]; then MIN_IOS="13.0"; else MIN_IOS="12.0"; fi

curl -fsSL -o "$SRC/ios/ios.toolchain.cmake" "$TOOLCHAIN_URL"

cmake -S "$SRC/ios" -B "$BUILD" -G Ninja \
    -DCMAKE_TOOLCHAIN_FILE="$SRC/ios/ios.toolchain.cmake" \
    -DPLATFORM="$PLATFORM" \
    -DDEPLOYMENT_TARGET="$MIN_IOS" \
    -DCMAKE_BUILD_TYPE=Release \
    -DUSE_LIBIDN2=OFF \
    -DCURL_USE_LIBPSL=OFF \
    -DUSE_NGHTTP2=OFF \
    -DCMAKE_POLICY_VERSION_MINIMUM=3.5
cmake --build "$BUILD" --config Release --target chiaki-lib

rm -rf "$OUT"
mkdir -p "$OUT/lib" "$OUT/include"
find "$BUILD" -name "*.a" -print0 | xargs -0 libtool -static -o "$OUT/lib/libchiaki_complete.a"
cp -R "$SRC/lib/include/chiaki" "$OUT/include/"
# A fordításkor generált config.h az irányadó.
GENERATED="$(find "$BUILD" -path '*include/chiaki/config.h' | head -1)"
if [ -n "$GENERATED" ]; then cp "$GENERATED" "$OUT/include/chiaki/config.h"; fi
echo "Kész: $OUT"
ls -la "$OUT/lib"
