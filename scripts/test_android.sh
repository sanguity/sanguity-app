#!/usr/bin/env bash
# Runs the app on the simulated Android phone adb is connected to, in flight mode: first the tests in integration_test/,
# then the release app, opened in the ways a person opens it, and with a file from another app. Not for a phone of
# your own: any copy of the app on it goes first, with its records, and flight mode and a few settings stay changed. It needs
# an emulator without Google Play, whose shell can be root.
# Usage: bash scripts/test_android.sh <release apk>     (the engine fetched, and packaged for Android)
# Leaves the phone's log and a picture of each opening in out/, and the figures in $GITHUB_STEP_SUMMARY.
set -euo pipefail
apk=${1:?Usage: $0 <release apk>}
cd "$(dirname "$0")/.."
# shellcheck source=scripts/android.sh
source scripts/android.sh
name=Ben              # adb can't type an accent
same_process() { [ "$(process)" = "$pid" ] || fail "the process was $pid and is now '$(process)' ($1)"; }

begin

# shellcheck source=scripts/env.sh
source scripts/env.sh
# in_the_app <test>: one test in integration_test/, in a build of its own, on a phone without the app
in_the_app() {
  local said=$out/$1.txt
  echo "== integration_test/$1.dart"
  adb uninstall $app >/dev/null 2>&1 || true
  timeout 1500 flutter test "integration_test/$1.dart" --reporter expanded | tee "$said" \
    || fail "integration_test/$1.dart failed, or took over 25 minutes"
  grep -q 'All tests passed!' "$said" || fail "integration_test/$1.dart didn't run"
}
in_the_app phone_test
in_the_app first_opening_test

echo "== The release app"
adb uninstall $app >/dev/null 2>&1 || true   # the test's build is another app to Android: another key
limit=300 adb install "$apk"
opened=$(readies)
{ echo; echo "| Opening | Seconds to ready | Memory (PSS), MB |"; echo "|---|---|---|"; } >> "$summary"

tap_icon
# Nothing is opened yet, so no "ready" is due: the time is that of the screen, up to a few seconds late
until_so 90 "the welcome" says "Welcome to Sanguity" "Who are these records for?"
at=$(adb shell "date +%s.%N" | tr -d '\r')
on_screen "the welcome" "Welcome to Sanguity" "Who are these records for?"
figures "the first, just installed, until the welcome shows" "$at"
until_so 30 "the name's field" tap 'class="android.widget.EditText"'
adb shell input text $name
until_so 30 "the name in the field" says "$name"
until_so 30 "the Start button" tap '"Start"'
until_so 90 "\"sanguity: ready\" (Start)" more_readies_than "$opened"
opened=$((opened + 1))
on_screen "the profile is made" "Records kept on this phone" "$name"
pid=$(process)

# Bold text is turned on or off while the app is behind: Android then closes the app's screen and makes it anew when it's
# opened, and keeps the process
bold=$(adb shell settings get secure font_weight_adjustment | tr -d '\r')
adb shell input keyevent KEYCODE_HOME
until_so 30 "the app to go behind" behind
adb shell settings put secure font_weight_adjustment "$([ "$bold" = 300 ] && echo 0 || echo 300)"
sleep 3
tap_icon
opening "Android had closed the screen, not the process" "Records kept on this phone" "$name"
same_process "after Android closed the screen"

# Back. Newer Androids only hide the screen then, so no other "ready" is due
adb shell input keyevent KEYCODE_BACK
until_so 30 "the app to go behind" behind
sleep 3
if adb shell dumpsys activity activities | grep "ActivityRecord{.* $app/" >/dev/null; then
  echo "Back: Android $(adb shell getprop ro.build.version.release | tr -d '\r') hid the screen"
  tap_icon
  on_screen "after Back" "Records kept on this phone" "$name"
  [ "$(readies)" = "$opened" ] || fail "the screen was only hidden, and yet it opened the engine again"
else
  echo "Back: Android $(adb shell getprop ro.build.version.release | tr -d '\r') closed the screen"
  tap_icon
  opening "after Back" "Records kept on this phone" "$name"
fi
in_front || fail "the app isn't in front after Back"
same_process "after Back"

adb shell am force-stop $app
until_so 30 "the process to stop" gone
tap_icon
opening "after the app was stopped" "Records kept on this phone" "$name"
[ "$(process)" != "$pid" ] || fail "the process wasn't stopped"

echo "== A file from another app"
adding=/data/data/$app/files/sanguity/tmp/adding
home="Records kept on this phone"
file=Quorvelin-labs.json                # a name that no line of Android's own has
adb shell "echo '{\"resourceType\": \"Bundle\", \"type\": \"collection\"}' > /sdcard/Download/$file"
file_id() {
  adb shell "content query --uri content://media/external/file --projection _id --where \"_display_name='$file'\"" \
    | tr -d '\r' | sed -nE 's/^Row: 0 _id=([0-9]+).*/\1/p'
}
known_to_android() { [ -n "$(file_id)" ]; }
until_so 60 "Android to know the file" known_to_android
id=$(file_id)
# send <address>: "Open with" in another app, Sanguity chosen
send() {
  adb shell am start -a android.intent.action.VIEW -t application/json -d "$1" --grant-read-uri-permission "${@:2}"
}
stopped() { adb shell am force-stop $app; until_so 30 "the process to stop" gone; }
# locked_with_it: the app asks for the PIN, and until then nothing is copied, nor is the file's name anywhere
locked_with_it() {
  until_so 90 "Android to ask for the PIN" asks_pin
  sleep 5
  look
  lacks "$screen" -iE "quorvelin|\b$name\b" || fail "locked, and yet a screen reader gets the file's name, or whose records they are"
  ! there $adding/0 || fail "a file was copied while the app was locked"
}
home_again() { type_pin; until_so 90 "$home" says "$home" "$name"; }
copied() { there $adding/0; }
same_file() { [ "$(adb shell "su 0 cat $adding/0" | md5sum)" = "$(adb shell "cat /sdcard/Download/$file" | md5sum)" ]; }
until_so 120 "a PIN, without Android's own lock screen" has_pin

stopped
send "content://media/external/file/$id" -p $app   # -p: Android looks in the app for who opens such a file
locked_with_it
home_again
until_so 60 "the file to be copied" copied
same_file || fail "the copy isn't the file"
! there $adding/1 || fail "there's a second one"
echo "Sent to the app while it was closed and locked: copied once it was open"

# Android makes the screen anew: the copy goes, as nothing took it, and the file isn't sent another time
opened=$(readies)
adb shell input keyevent KEYCODE_HOME
until_so 30 "the app to go behind" behind
adb shell settings put secure font_weight_adjustment "$([ "$bold" = 300 ] && echo 300 || echo 0)"
sleep 3
tap_icon
until_so 90 "\"sanguity: ready\" (made anew after a file)" more_readies_than "$opened"
home_again
sleep 10
! there $adding/0 || fail "the file was sent a second time"

# Sent, and the app ended behind another before anybody unlocked it: the file waits all the same
stopped
send "content://media/external/file/$id" -p $app
locked_with_it
adb shell input keyevent KEYCODE_HOME
until_so 30 "the app to go behind" behind
sleep 2
adb shell am kill $app
until_so 30 "the app to be ended" gone
tap_icon
locked_with_it
home_again
until_so 60 "the file to be copied, after the app was ended" copied
same_file || fail "the copy isn't the file, after the app was ended"

# An address that names one of the app's own files, from an app that asks for its part by name
stopped
there /data/data/$app/no_backup/data-key || fail "the key isn't where it's looked for"
send "file:///data/data/$app/no_backup/data-key" -n $app/.SentActivity
locked_with_it
home_again
sleep 10
! there $adding/0 || fail "another app had one of the app's own files copied"
lacks <(grep -aE " flutter *: |sanguity\.app" "$log") -i quorvelin || fail "the app logged the file's name"
adb shell locksettings clear --old $pin

versions=$(grep -oE 'Python 3\.[0-9.]+, SQLite .*' "$log" | tail -1) || fail "the engine's versions aren't in the log"
{ echo; echo "$versions"; } | tee -a "$summary"
no_crash
echo OK
