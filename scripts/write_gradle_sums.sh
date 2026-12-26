#!/usr/bin/env bash
# Writes the SHA-256 of what Gradle fetches, and android/gradle/verification-metadata.xml doesn't have yet, into that file. It builds
# the app in each way the checks do, as Gradle only fetches some things on the way. Read the change afterwards: docs/releasing.md
# Usage: bash scripts/write_gradle_sums.sh     (after `bash scripts/package_python.sh Android` and `bash scripts/build_tesseract.sh Android`)
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
write() { android/gradlew -p android --console=plain --write-verification-metadata sha256 "$@"; }
# Flutter first writes down which plugins that kind of app has: a release goes without the tests'
flutter build apk --config-only --release
write :app:assembleRelease :app:bundleRelease
flutter build apk --config-only --debug
write :app:assembleDebug :app:assembleProfile :app:testDebugUnitTest
