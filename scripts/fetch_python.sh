#!/usr/bin/env bash
# Gets the Python that goes in the app, what lets Dart call it, and the Python that packs it all on this computer. serious_python
# would fetch them itself, but takes whatever comes. Here each must be, to the last byte, the file it was when its SHA-256 was
# written down: if one isn't, it all stops and says which.
# Usage: bash scripts/fetch_python.sh Android|iOS [--after]     (scripts/package_python.sh runs both)
#   --after: once serious_python has run, that it used these and fetched no other.
# Leaves them in build/python-fetched/, which scripts/env.sh names to serious_python. What's there already is looked at again.
set -euo pipefail
[[ ${1:-} =~ ^(Android|iOS)$ && ${2:---after} = --after && $# -le 2 ]] || { echo "Usage: $0 Android|iOS [--after]" >&2; exit 2; }
cd "$(dirname "$0")/.."
to=$PWD/build/python-fetched

# The versions that this serious_python asks for, by its python_versions.properties. docs/releasing.md says how to change them
packager=6.2.0
version=3.14.11 made=20261221 bridge=1.12.0 desktop=20261215

# Built from Python's own source, with SQLite and OpenSSL. The sums are those GitHub shows on the release's page, of 22 December 2026
python=https://github.com/flet-dev/python-build/releases/download/$made
# The sums: as above, of 22 December 2026
bridges=https://github.com/flet-dev/dart-bridge/releases/download/v$bridge
# The sums: from the release's own SHA256SUMS, and the same on its page
desktops=https://github.com/astral-sh/python-build-standalone/releases/download/$desktop

# Which phone or computer it's for, its sum, where it goes, where it's from
files="
Android 18eb14ec5de34aa74cad8f3fbff8ad349e6477611d971523496e0d7ef3cc25b0 android/python-android-dart-$version-arm64-v8a.tar.gz $python
Android 11e34d94a5e2e06c206802fcaf0f1bc87eef3058ee248ad52a76d9e4aa9b7327 android/python-android-dart-$version-x86_64.tar.gz $python
Android 711777201d5fd49b564b8701c18d7d6adb61f535593e806605083ccc76f7d6a2 android/python-android-dart-$version-armeabi-v7a.tar.gz $python
Android 34df57631381d163e722c22e93210f22b4056f119609d0009c86a3d8f5d8ed64 android/libdart_bridge-android-arm64-v8a-py3.14.so $bridges
Android d53528f6a8896083330ad7956dfeac7e31e6dfda9dc0ec3be8b867f60c0b4dad android/libdart_bridge-android-x86_64-py3.14.so $bridges
Android 46f16cddf53095c91a950b1b6ae4bf1525a1c2732c1625dc3410fb6c09aaa6f4 android/libdart_bridge-android-armeabi-v7a-py3.14.so $bridges
iOS d34d0537de8749afbd03bb202ff04848e5266f014e29fd1b0099ce442b13bc70 python-build/v$version-$made/python-ios-dart-$version.tar.gz $python
iOS 9b244419c230199cccefc47b00648eaee975c14002963002bffacdcbae84c3e3 dart-bridge/v$bridge/dart_bridge-apple.xcframework.zip $bridges
Linux-x86_64 af8720bd1e0d71d84f3da6cbf0d8ac93fc1bc381e868f173c880a3f134bd0b19 python-build-standalone/$desktop/cpython-$version+$desktop-x86_64-unknown-linux-gnu-install_only_stripped.tar.gz $desktops
Linux-aarch64 0d5e1d3b73331d78d11d2d8653f20fb6efb1ac2fac62845cd7fdd87dc2da2758 python-build-standalone/$desktop/cpython-$version+$desktop-aarch64-unknown-linux-gnu-install_only_stripped.tar.gz $desktops
Darwin-arm64 31560ea435133f1f81691492e56a84471e618ce242a835eb87e24c79c57c993c python-build-standalone/$desktop/cpython-$version+$desktop-aarch64-apple-darwin-install_only_stripped.tar.gz $desktops
Darwin-x86_64 9e108fdb39f20ebcd1e618c3ece8d34e9b98731429e5f81729c867e94604b191 python-build-standalone/$desktop/cpython-$version+$desktop-x86_64-apple-darwin-install_only_stripped.tar.gz $desktops"

sum() { if command -v sha256sum >/dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1; }
stop() { echo "FAIL: $1" >&2; exit 1; }

computer=$(uname -s)-$(uname -m)
grep -q "^$computer " <<<"$files" || stop "scripts/fetch_python.sh knows no Python that packs the app on $computer"
has=$(sed -n '/^  serious_python:$/,/^    version: /s/^    version: "\(.*\)"$/\1/p' pubspec.lock)
[ "$has" = "$packager" ] ||
  stop "scripts/fetch_python.sh has the files for serious_python $packager, but pubspec.lock has $has: see docs/releasing.md"

mkdir -p "$to"
while IFS= read -r file; do
  name=${file#"$to"/}
  if ! cut -d' ' -f3 <<<"$files" | grep -qxF -- "$name"; then
    [ "${2:-}" != --after ] || stop "serious_python fetched $name itself, and nobody looked at it"
    rm "$file"
  fi
done < <(find "$to" -type f)

while read -r who want name address; do
  [[ $who = "$1" || $who = "$computer" ]] || continue
  file=$to/$name address=$address/$(basename "$name")
  if [ ! -f "$file" ] || [ "$(sum "$file")" != "$want" ]; then
    [ "${2:-}" != --after ] || stop "build/python-fetched/$name was changed while the app's Python was packed"
    mkdir -p "$(dirname "$file")"
    curl -sSfL --retry 3 -o "$file.part" "$address"
    is=$(sum "$file.part")
    [ "$is" = "$want" ] || { rm "$file.part"; stop "$address isn't the file it was: its SHA-256 is $is, not $want"; }
    mv "$file.part" "$file"
  fi
done <<<"$files"
[ "${2:-}" = --after ] || echo "Python $version for $1 and for this computer: each file is the one it was"
