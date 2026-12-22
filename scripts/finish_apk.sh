#!/usr/bin/env bash
# Trial: puts Python loose in a built app package, then aligns and signs it again with a key made for this run.
# Usage: bash scripts/finish_apk.sh <built apk> <finished apk>
set -euo pipefail
tools=$(find "$ANDROID_HOME/build-tools" -mindepth 1 -maxdepth 1 | sort -V | tail -1)
key=${RUNNER_TEMP:-/tmp}/trial.keystore
[ -f "$key" ] || keytool -genkeypair -keystore "$key" -storepass android -keypass android -alias trial \
  -keyalg RSA -keysize 2048 -validity 30 -dname CN=trial
cp "$1" "$2.loose"
build/build_python_*/python/bin/python3 scripts/loose_python.py "$2.loose"
"$tools/zipalign" -P 16 -f 4 "$2.loose" "$2"
rm "$2.loose"
"$tools/apksigner" sign --ks "$key" --ks-pass pass:android "$2"
"$tools/apksigner" verify "$2"
ls -l "$1" "$2"
