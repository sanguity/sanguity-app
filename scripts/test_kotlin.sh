#!/usr/bin/env bash
# The part of the Android app that copies what other apps hand over, and when a hospital's key counts as gone, tried without a phone.
# Usage: bash scripts/test_kotlin.sh     (kotlinc and java from the PATH, as on GitHub's machines)
set -euo pipefail
cd "$(dirname "$0")/.."
code=android/app/src
built=$(mktemp -d)
trap 'rm -rf "$built"' EXIT
kotlinc $code/main/kotlin/com/sanguity/app/{Copying,NoSuchKey}.kt $code/test/kotlin/com/sanguity/app/{Copying,NoSuchKey}Test.kt \
  -include-runtime -d "$built/test.jar"
for test in Copying NoSuchKey; do timeout 60 java -cp "$built/test.jar" "com.sanguity.app.${test}TestKt"; done
