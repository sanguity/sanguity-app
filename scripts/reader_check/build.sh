#!/usr/bin/env bash
# Builds the check of the walled-off reader (this folder) with the Android SDK's own tools, and signs it.
# Usage: bash scripts/reader_check/build.sh <output apk> <keystore>     (its password is "android"; needs $ANDROID_HOME with an
# NDK, and Java)
set -euo pipefail
out=${1:?Usage: $0 <output apk> <keystore>} key=${2:?Usage: $0 <output apk> <keystore>}
here=$(cd "$(dirname "$0")" && pwd)
newest() { find "$1" -mindepth 1 -maxdepth 1 -name "$2" | sort -V | tail -1; }
tools=$(newest "$ANDROID_HOME/build-tools" '[0-9]*')
sdk=$ANDROID_HOME/platforms/android-36/android.jar
ndk=$(newest "$ANDROID_HOME/ndk" '[0-9]*')
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
mkdir -p "$work"/{classes,assets,apk/lib/x86_64,apk/lib/arm64-v8a}

javac -nowarn -source 17 -target 17 -classpath "$sdk" -d "$work/classes" "$here/ReaderCheck.java"
"$tools/d8" --release --min-api 28 --lib "$sdk" --output "$work/apk" "$work"/classes/com/sanguity/app/check/*.class
for abi in x86_64 arm64-v8a; do
  "$ndk"/toolchains/llvm/prebuilt/*/bin/clang --target="${abi/arm64-v8a/aarch64}-linux-android28" -std=c11 -Wall -shared -fPIC \
    -Wl,-z,max-page-size=16384 -Wl,-soname,libreadercheck.so -o "$work/apk/lib/$abi/libreadercheck.so" "$here/check.c" "$here/ways.c" -ldl
done
cp "$here/reader_check.py" "$here/reader_hello.py" "$work/assets/"
cp -r "$here/../../testdata/papers" "$here/papers.py" "$work/assets/"
mv "$work/assets/papers.py" "$work/assets/papers/"
"$tools/aapt2" link --manifest "$here/AndroidManifest.xml" -I "$sdk" -A "$work/assets" -o "$work/check.apk"
(cd "$work/apk" && zip -qr ../check.apk classes.dex lib)
"$tools/zipalign" -f -P 16 4 "$work/check.apk" "$out"
"$tools/apksigner" sign --ks "$key" --ks-pass pass:android "$out"
