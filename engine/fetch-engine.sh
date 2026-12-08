#!/bin/bash
# G-Sub Android: a Chiaki Remote Play motor forrásának letöltése (ugyanaz a rögzített változat, mint iPhone-on).
# Az Android-fordítás a Gradle-ből, közvetlenül ebből a forrásból készül.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ENGINE_REPO="https://github.com/ForWard-Technologies-LLC/Pylux"
ENGINE_SHA="$(grep -m1 '^ENGINE_SHA=' "$HERE/build-engine.sh" | cut -d'"' -f2)"
SRC="$HERE/src"
if [ ! -d "$SRC/.git" ]; then
    rm -rf "$SRC"
    git init -q "$SRC"
    git -C "$SRC" remote add origin "$ENGINE_REPO"
    git -C "$SRC" fetch -q --depth 1 origin "$ENGINE_SHA"
    git -C "$SRC" checkout -q FETCH_HEAD
fi
git -C "$SRC" submodule update --init --depth 1 \
    third-party/nanopb third-party/jerasure third-party/gf-complete third-party/curl \
    android/app/src/main/cpp/oboe

# A játék hangja a telefonon kikapcsolható (alapból ki van kapcsolva, mert a hang a tévén szól):
# a GSUB_MUTE környezeti változó esetén a motor nem kap hangkimenetet.
JNI="$SRC/android/app/src/main/cpp/chiaki-jni.c"
if ! grep -q GSUB_MUTE "$JNI"; then
    sed -i 's|^\(\s*\)chiaki_session_set_audio_sink(&session->session, &audio_sink);|\1if(!getenv("GSUB_MUTE")) chiaki_session_set_audio_sink(\&session->session, \&audio_sink);|' "$JNI"
fi
grep -q 'getenv("GSUB_MUTE")' "$JNI" || { echo "A hangkapcsoló beillesztése nem sikerült"; exit 1; }
grep -q '#include <stdlib.h>' "$JNI" || sed -i '0,/#include/s//#include <stdlib.h>\n#include/' "$JNI"
echo "Motor forrása kész: $SRC"
