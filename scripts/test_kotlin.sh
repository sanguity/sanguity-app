#!/usr/bin/env bash
# The part of the Android app that copies what other apps hand over, tried without a phone.
# Usage: bash scripts/test_kotlin.sh     (kotlinc and java from the PATH, as on GitHub's machines)
set -euo pipefail
cd "$(dirname "$0")/.."
code=android/app/src
built=$(mktemp -d)
trap 'rm -rf "$built"' EXIT
kotlinc $code/main/kotlin/com/sanguity/app/Copying.kt $code/test/kotlin/com/sanguity/app/CopyingTest.kt \
  -include-runtime -d "$built/test.jar"
timeout 60 java -jar "$built/test.jar"
