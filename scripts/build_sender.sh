#!/usr/bin/env bash
# Builds the app in scripts/sender/, which sends files to Sanguity on a simulated Android phone (scripts/test_android.sh,
# scripts/test_android_pages.sh).
# Usage: bash scripts/build_sender.sh <apk to make> [a zip for it to send]     (javac from the PATH; $ANDROID_HOME with a platform and build tools)
set -euo pipefail
apk=$(realpath -m "${1:?Usage: $0 <apk> [zip]}")
carried=${2:+$(realpath "$2")}
cd "$(dirname "$0")/sender"
newest() { find -L "$ANDROID_HOME" -path "$1" | sort -V | tail -1; }
tools=$(dirname "$(newest '*/build-tools/*/d8')")
platform=$(newest '*/platforms/android-3[5-9]*/android.jar')
built=$(mktemp -d)
trap 'rm -rf "$built"' EXIT
javac -nowarn --release 11 -cp "$platform" -d "$built/classes" ./*.java
"$tools/d8" --min-api 28 --lib "$platform" --output "$built" $(find "$built/classes" -name '*.class')
mkdir "$built/assets"
[ -z "$carried" ] || cp "$carried" "$built/assets/carried"
"$tools/aapt2" link -A "$built/assets" --manifest AndroidManifest.xml -I "$platform" -o "$built/app.apk"
(cd "$built" && jar uf app.apk classes.dex)
"$tools/zipalign" 4 "$built/app.apk" "$built/aligned.apk"
keytool -genkeypair -keystore "$built/key" -storepass android -alias a -keyalg RSA -dname CN=sender 2>/dev/null
"$tools/apksigner" sign --ks "$built/key" --ks-pass pass:android --out "$apk" "$built/aligned.apk"
