#!/usr/bin/env bash
# Builds the last version people had, from its own source, for scripts/test_android_update.sh: the commit in
# scripts/last_build.txt, for a simulated phone. It's built and not downloaded, as not every version people try is a release.
# After each version that people get, its commit goes in that file, and the version code in pubspec.yaml goes up.
# Usage: bash scripts/build_last.sh <apk to make>     (Flutter from the PATH, and the Android SDK)
set -euo pipefail
apk=$(realpath -m "${1:?Usage: $0 <apk to make>}")
cd "$(dirname "$0")/.."
commit=$(cat scripts/last_build.txt)
[[ $commit =~ ^[0-9a-f]{40}$ ]] || { echo "scripts/last_build.txt must hold one full commit (40 characters)" >&2; exit 1; }
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
git cat-file -e "$commit^{commit}" 2>/dev/null || git fetch -q --depth 1 origin "$commit"
git archive "$commit" | tar x -C "$work"
cd "$work"
flutter pub get --enforce-lockfile
bash scripts/fetch_engine.sh
bash scripts/package_python.sh Android
[ ! -e scripts/build_tesseract.sh ] || bash scripts/build_tesseract.sh Android
# shellcheck source=scripts/env.sh
source scripts/env.sh
flutter build apk --release --split-per-abi --target-platform android-x64
mkdir -p "$(dirname "$apk")"
cp build/app/outputs/flutter-apk/app-x86_64-release.apk "$apk"
echo "Built $commit"
