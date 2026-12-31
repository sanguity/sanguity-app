#!/usr/bin/env bash
# On the simulated Android phone adb is connected to, one with memory pages of 16 KB, in flight mode: opens the release app, has
# another app send it the engine's MyChart sample, reads and adds that, and saves a backup. A library that doesn't fit such pages
# ends the app here. Not for a phone of your own: any copy of the app on it goes first, with its records and all of Downloads. It
# needs an emulator without Google Play.
# Usage: bash scripts/test_android_pages.sh <release apk>     (after scripts/samples.py; needs what scripts/build_sender.sh does)
# Leaves the phone's log and pictures in out/.
set -euo pipefail
apk=${1:?Usage: $0 <release apk>}
cd "$(dirname "$0")/.."
# shellcheck source=scripts/android.sh
source scripts/android.sh
name=Ben              # adb can't type an accent
home="There are no records here yet"
sample=build/samples/MyChart.zip
[ -f "$sample" ] && [ -f build/samples/expected.json ] || fail "the file to add isn't there: run scripts/samples.py first"
# of_it <what>: what a computer's review of the sample says, which the phone's has to say too
of_it() { python3 -I -c 'import json, sys; print(json.load(open("build/samples/expected.json"))["MyChart.zip"][sys.argv[1]])' "$1"; }
# (it goes in by itself, so what's said is said once it's added)
found=$(of_it button | sed -E 's/^Add (.*)$/\1 added/') left=$(of_it left | sed -E "s/'/.{1,6}/g; s/\. .*//")

pages=$(adb shell getconf PAGE_SIZE | tr -d '\r')
[ "$pages" = 16384 ] || fail "this phone's memory pages have $pages bytes, not 16384, so it would show nothing"
carried=$(mktemp -d)
bash scripts/build_sender.sh "$carried/sender.apk" "$sample"
begin
adb shell svc power stayon true
adb shell settings put system screen_off_timeout 1800000
adb shell "rm -rf /sdcard/Download/*"
adb install "$carried/sender.apk"
rm -r "$carried"
limit=300 adb install "$apk"
echo "Android $(adb shell getprop ro.build.version.release | tr -d '\r'), pages of $pages bytes"

step "Opened"
tap_icon
until_so 120 "the welcome" ask_welcome
type_in 1 $name
until_so 30 "the name in the field" says "$name"
press '"Start"'
until_so 120 "the profile" says "$home" "$name"
picture pages-opened

step "The MyChart sample"
adb shell am start -f 0x18000000 -n com.sanguity.sender/.Sender --es how carried
until_so 60 "the question whose records these are" mentions "Add to $name.{1,6}s records" 'Sent by another app:'
sleep 2   # a tap just as it comes is taken for one that was meant for what was there before
press '"Add"'
until_so 180 "that it was added: $found" mentions "$found" "$left"
picture pages-added
sleep 2   # as above
press '"Done"'

step "A backup"
to_backups
to_sheet
press "$save_button"
until_so 90 "the page to say when the backup was saved" mentions '"Backup: saved on '
picture pages-backup
file=$(adb shell "ls /sdcard/Download" | tr -d '\r')
[[ $file =~ ^Sanguity-backup-[0-9-]+\.sanguity$ ]] || fail "what's in Downloads isn't just a backup: $file"
[ "$(adb shell "tail -c 8 /sdcard/Download/$file")" = SGPHONE2 ] || fail "$file isn't a whole backup"

no_crash
adb uninstall com.sanguity.sender
echo "- With memory pages of 16 KB the Android app opens, adds the MyChart sample ($found) and saves a backup" | tee -a "$summary"
echo OK
