#!/usr/bin/env bash
# Builds the app for a real iPhone, as an archive that's ready to be signed, and looks at what's in it.
# Usage, on a Mac: bash scripts/archive_iphone.sh     (after `bash scripts/package_python.sh iOS`)
# Leaves build/ios/archive/Runner.xcarchive, or none if something is wrong with it. Nothing in it is signed: that comes with
# handing it in.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
archive=build/ios/archive/Runner.xcarchive
rm -rf "$archive"
# One that failed must not lie where it could be handed in. On GitHub it stays, to be looked at: the machine goes anyway
ended() { [ "$1" = 0 ] || [ -n "${CI:-}" ] || rm -rf "$archive"; }
trap 'ended $?' EXIT
# Without this the first build phase in Xcode stops an archive
FLUTTER_XCODE_ARCHIVED_BY_SCRIPT=YES flutter build ipa --release --no-codesign
app=$archive/Products/Applications/Runner.app
# Apple wants a program's reasons in its own framework, and these come without. They're put in here and not before the
# build, as that would break the signature of those who made them. Handing the archive in signs all of it anew.
for reasons in ios/PrivacyManifests/*.xcprivacy; do
  framework=$app/Frameworks/$(basename "$reasons" .xcprivacy).framework
  [ -d "$framework" ] || { echo "FAIL: $reasons is for a framework that isn't in the app" >&2; exit 1; }
  [ ! -e "$framework/PrivacyInfo.xcprivacy" ] || { echo "FAIL: $framework has reasons of its own now: remove $reasons" >&2; exit 1; }
  cp "$reasons" "$framework/PrivacyInfo.xcprivacy"
done
python3 scripts/check_packages.py "$app/serious_python_darwin_serious_python_darwin.bundle/site-packages"
python3 scripts/check_iphone.py "$app"
python3 scripts/licences.py --check "$app"
# Python finds the app's own code for pictures by these names (python/phone_host/eyes.py), and nothing else in the app uses them
exported=$(xcrun dyld_info -exports "$app/Runner")
for name in eyes_page eyes_words eyes_free eyes_stop; do
  grep -qw "_$name" <<<"$exported" || { echo "FAIL: the app doesn't let Python find $name" >&2; exit 1; }
done
