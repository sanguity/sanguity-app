#!/usr/bin/env bash
# Fails unless the Python inside built Android apps is what its sources make (scripts/check_source.py says what that covers). All
# it compares with is fetched here anew, by the same commits and checksums: the engine at engine.txt's commit, the packages of
# python/requirements.txt, Python itself, and serious_python's one file, by pubspec.lock. So what built the app isn't asked.
# Usage: bash scripts/check_source.sh <apk>...     (on Linux or a Mac, with the network; it puts the engine in python/engine/ again)
set -euo pipefail
[ $# -gt 0 ] || { echo "Usage: $0 <apk>..." >&2; exit 2; }
apks=(); for apk in "$@"; do apks+=("$(cd "$(dirname "$apk")" && pwd)/$(basename "$apk")"); done
cd "$(dirname "$0")/.."
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
sum() { if command -v sha256sum >/dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1; }

bash scripts/fetch_engine.sh
bash scripts/fetch_python.sh Android
cp -R build/python-fetched/android "$work/android"
for archive in build/python-fetched/python-build-standalone/*/*.tar.gz; do tar -xzf "$archive" -C "$work"; done
python=$work/python/bin/python3

for kind in arm64-v8a x86_64; do
  "$python" -I -m pip download -q --disable-pip-version-check --no-input --no-deps --only-binary :all: --require-hashes \
    --platform "android_24_${kind//-/_}" --python-version 3.14 --implementation cp --abi cp314 \
    --extra-index-url https://pypi.flet.dev -r python/requirements.txt -d "$work/wheels/$kind"
done

# What finds Python's compiled modules on the phone. Its sum in pubspec.lock is the whole package's
part=serious_python_android
read -r want version < <(awk -v part="  $part:" '$0 == part {on = 1} on && /sha256:/ {sum = $2} on && /version:/ {print sum, $2; exit}' pubspec.lock | tr -d '"')
from=https://pub.dev/api/archives/$part-$version.tar.gz
curl -sSfL --retry 3 -o "$work/part.tar.gz" "$from"
is=$(sum "$work/part.tar.gz")
[ "$is" = "$want" ] || { echo "FAIL: $from isn't the file it was: its SHA-256 is $is, not $want" >&2; exit 1; }
mkdir "$work/part"
tar -xzf "$work/part.tar.gz" -C "$work/part"
cp "$work/part/python/_sp_bootstrap.py" "$work/"

"$python" -I scripts/check_source.py "$work" "${apks[@]}"
