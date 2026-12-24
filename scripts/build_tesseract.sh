#!/usr/bin/env bash
# Builds what reads the words in a picture on Android: Tesseract, and Leptonica, which it needs, from their releases' sources, as
# two static libraries for each kind of phone (android/app/src/main/cpp/CMakeLists.txt puts them in libwords.so); and gets the
# English data it reads by. Only what a picture of plain grey pixels takes: no format of picture, archive or network is built in.
# Usage: bash scripts/build_tesseract.sh Android|host
#   Android: needs the Android SDK with CMake, and gets the NDK below if it isn't there. host: libwords.so for this computer, to try cpp/words.c
#   with (python/tests/test_eyes.py); needs a C++ compiler and CMake ($CMAKE, or on the PATH).
# Leaves it all in build/tesseract/. What's there already from this same script stays.
set -euo pipefail
case "${1:-}" in Android) kinds=(arm64-v8a x86_64) ;; host) kinds=(host) ;; *) echo "Usage: $0 Android|host" >&2; exit 2 ;; esac
cd "$(dirname "$0")/.."
root=$PWD to=$PWD/build/tesseract
ndk_version=28.2.13676358   # Flutter's own (flutter.ndkVersion), which builds the rest of the app
least=28                    # Android 9, as minSdk in android/app/build.gradle.kts

# Leptonica's sum is the one on its release's page. Tesseract's page has none for its source, nor has tessdata_fast's: these are
# of what the tag 5.5.6 (commit fd17c671c51d6f752f5497345b8cd789297042a6) and this commit hold
leptonica=(leptonica-1.87.0 c73363397f96eb1295602bf44d708a994ad42046c791bf03ea0505d829bdb6a7
  https://github.com/DanBloomberg/leptonica/releases/download/1.87.0/leptonica-1.87.0.tar.gz)
tesseract=(tesseract-5.5.6 0344a7f4dee60cb59aa3898537db71e704657e7ed5d1ab3d4abf21f15c8a6cdd
  https://github.com/tesseract-ocr/tesseract/archive/refs/tags/5.5.6.tar.gz)
english=(eng.traineddata 7d4322bd2a7749724879683fc3912cb542f19906c83bcc1a52132556427170b2
  https://raw.githubusercontent.com/tesseract-ocr/tessdata_fast/87416418657359cb625c412a48b6e1d6d41c29bd/eng.traineddata)

sum() { if command -v sha256sum >/dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1; }
this=$(sum scripts/build_tesseract.sh)
made() { [ "$(cat "$to/$1/made-by" 2>/dev/null)" = "$this" ]; }

work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
# get <name> <sum> <address>: the file is $work/<name>, or it all stops here
get() {
  curl -sSfL --retry 3 -o "$work/$1" "$3"
  [ "$(sum "$work/$1")" = "$2" ] || { echo "$3 isn't the file it was: its SHA-256 is $(sum "$work/$1"), not $2" >&2; exit 1; }
}

if ! made .assets; then   # (its mark beside it, as all in the folder goes in the app)
  get "${english[@]}"
  rm -rf "$to/assets"; mkdir -p "$to/assets" "$to/.assets"
  mv "$work/${english[0]}" "$to/assets/"
  echo "$this" > "$to/.assets/made-by"
fi

cmake=${CMAKE:-$(command -v cmake || true)}
if [ -z "$cmake" ] && [ -n "${ANDROID_HOME:-}" ]; then
  cmake=$(find "$ANDROID_HOME/cmake" -path '*/bin/cmake' 2>/dev/null | sort -V | tail -1)
fi

unpacked=
sources() {
  [ -z "$unpacked" ] || return 0
  get "${leptonica[@]}"; get "${tesseract[@]}"
  mkdir "$work/src"
  tar -xzf "$work/${leptonica[0]}" -C "$work/src"; tar -xzf "$work/${tesseract[0]}" -C "$work/src"
  # Tesseract's build asks for this on Android, for 32-bit processors only: so there's nothing in it
  mkdir "$work/none"
  echo 'add_library(CpuFeatures::ndk_compat INTERFACE IMPORTED)' > "$work/none/CpuFeaturesNdkCompatConfig.cmake"
  unpacked=yes
}

build() {
  local kind=$1 at=$work/$1 both
  made "$kind" && { echo "Tesseract for $kind: there already"; return 0; }
  [ -n "$cmake" ] || { echo "CMake not found: set CMAKE or ANDROID_HOME" >&2; exit 1; }
  sources
  both=(-DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF -DCMAKE_POSITION_INDEPENDENT_CODE=ON -DCMAKE_INSTALL_LIBDIR=lib
    # No folder's name of whoever builds it, no part that nothing uses, and Leptonica says nothing of a picture anywhere
    "-DCMAKE_C_FLAGS=-ffile-prefix-map=$work=. -ffunction-sections -fdata-sections -g0 -DNO_CONSOLE_IO"
    "-DCMAKE_CXX_FLAGS=-ffile-prefix-map=$work=. -ffunction-sections -fdata-sections -g0")
  if [ "$kind" != host ]; then
    local ndk=${ANDROID_NDK:-${ANDROID_HOME:?the folder of the Android SDK}/ndk/$ndk_version}
    if [ ! -d "$ndk" ]; then   # as Gradle does
      "$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" "ndk;$ndk_version" < <(yes) > /dev/null
    fi
    both+=("-DCMAKE_TOOLCHAIN_FILE=$ndk/build/cmake/android.toolchain.cmake" "-DANDROID_ABI=$kind" "-DANDROID_PLATFORM=android-$least"
      -DANDROID_STL=c++_static -DCMAKE_FIND_ROOT_PATH_MODE_PACKAGE=BOTH)
  fi
  # Each step's words only if it fails
  quiet() { "$@" > "$work/said.txt" 2>&1 || { tail -60 "$work/said.txt" >&2; echo "FAIL: ${*:1:3}" >&2; exit 1; }; }
  quiet "$cmake" -S "$work/src/${leptonica[0]}" -B "$at/leptonica" "${both[@]}" "-DCMAKE_INSTALL_PREFIX=$at/there" -DBUILD_PROG=OFF \
    -DENABLE_ZLIB=OFF -DENABLE_PNG=OFF -DENABLE_GIF=OFF -DENABLE_JPEG=OFF -DENABLE_TIFF=OFF -DENABLE_WEBP=OFF -DENABLE_OPENJPEG=OFF
  quiet "$cmake" --build "$at/leptonica" --parallel "${JOBS:-4}"
  quiet "$cmake" --install "$at/leptonica"
  # Without the older engine, which the data has nothing for. (LEPT_TIFF_RESULT: what a program it would run says, had it a phone)
  quiet "$cmake" -S "$work/src/${tesseract[0]}" -B "$at/tesseract" "${both[@]}" "-DLeptonica_DIR=$at/there/lib/cmake/leptonica" \
    "-DCpuFeaturesNdkCompat_DIR=$work/none" -DLEPT_TIFF_RESULT=1 -DLEPT_TIFF_RESULT__TRYRUN_OUTPUT= \
    -DDISABLED_LEGACY_ENGINE=ON -DGRAPHICS_DISABLED=ON -DDISABLE_TIFF=ON -DDISABLE_ARCHIVE=ON -DDISABLE_CURL=ON -DOPENMP_BUILD=OFF \
    -DBUILD_TRAINING_TOOLS=OFF -DINSTALL_CONFIGS=OFF -DENABLE_CCACHE=OFF -DENABLE_PRECOMPILED_HEADERS=OFF
  quiet "$cmake" --build "$at/tesseract" --target libtesseract --parallel "${JOBS:-4}"
  rm -rf "${to:?}/$kind"; mkdir -p "$to/$kind/lib" "$to/$kind/include"
  cp "$at/tesseract/libtesseract.a" "$at/there/lib/libleptonica.a" "$to/$kind/lib/"
  cp -r "$work/src/${tesseract[0]}/include/tesseract" "$to/$kind/include/"
  cp "$at"/tesseract/include/tesseract/*.h "$to/$kind/include/tesseract/"
  if [ "$kind" = host ]; then host "$to/host"; fi
  echo "$this" > "$to/$kind/made-by"
  echo "Tesseract for $kind: built"
}

# cpp/words.c for this computer, with the same flags as on a phone where it has them
host() {
  "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror -fPIC -fvisibility=hidden "-I$1/include" -c "$root/android/app/src/main/cpp/words.c" -o "$work/words.o"
  "${CXX:-c++}" -shared -Wl,--gc-sections -Wl,--exclude-libs,ALL -o "$1/libwords.so" "$work/words.o" "$1/lib/libtesseract.a" "$1/lib/libleptonica.a" -lpthread -lm
}

for kind in "${kinds[@]}"; do build "$kind"; done
[ "$1" != host ] || host "$to/host"   # words.c may be a newer one
