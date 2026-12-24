#!/usr/bin/env bash
# Runs the app on the simulated Android phone adb is connected to, in flight mode: first the tests in integration_test/,
# then the release app, opened in the ways a person opens it. Not for a phone of your own: any copy of the app on it goes
# first, with its records, and flight mode, the clock, the time zone and a few settings stay changed.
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
# in_the_app <test> <flutter's options...>: one test in integration_test/, in a build of its own, on a phone without the app,
# or, where $again is set, with the app and its data as they are. What flutter says goes to out/, under the test's name
in_the_app() {
  local test=$1 said=$out/$1${again:+-again}.txt; shift
  echo "== integration_test/$test.dart $*"
  [ -n "${again:-}" ] || adb uninstall $app >/dev/null 2>&1 || true
  timeout 1500 flutter test "integration_test/$test.dart" --reporter expanded "$@" | tee "$said" \
    || fail "integration_test/$test.dart failed, or took over 25 minutes"
  grep -q 'All tests passed!' "$said" || fail "integration_test/$test.dart didn't run"
}
in_the_app phone_test
in_the_app first_opening_test
stopped_and_again() {   # <test> <what the log may not have>: once, and after the app was stopped
  local said
  in_the_app $1 --no-uninstall
  adb shell am force-stop $app
  until_so 30 "the process to stop" gone
  again=yes in_the_app $1 --no-uninstall --dart-define=OPENED_AGAIN=true
  for said in "$log" $out/$1*.txt; do
    lacks "$said" -iE "$2" || fail "a name or a search was logged: $said"
  done
}
stopped_and_again timeline_test 'avery|quorvane'
stopped_and_again medications_test 'fictionamide'
in_the_app labs_test
for said in "$log" $out/labs_test.txt; do
  lacks "$said" -i hemoglobin || fail "a lab's name was logged: $said"
done
in_the_app documents_test
for said in "$log" $out/documents_test.txt; do
  lacks "$said" -iE 'quorvane|iron tablets' || fail "a document's name, its words or a search was logged: $said"
done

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

# The engine's day, by the name it gives a backup: all it says of it for now
offers() {
  says "Sanguity-backup-$1.sanguity" && return
  tap '"Make a backup"' || true
  return 1
}
adb shell settings put global auto_time 0
evening=$(TZ=America/New_York date +%Y-%m-%d); next=$(date -d "$evening + 1 day" +%Y-%m-%d)
in_zone America/New_York
adb shell su 0 date "@$(TZ=America/New_York date -d "$evening 23:30" +%s)" >/dev/null
adb shell am force-stop $app
until_so 30 "the process to stop" gone
tap_icon
opening "at 23:30 in New York, when it's tomorrow in UTC" "Records kept on this phone" "$name"
until_so 90 "a backup of the evening, $evening" offers "$evening"
adb exec-out screencap -p > $out/day-evening.png
pid=$(process)
# back_in <zone> <day>: the app is left, the phone goes there, and the app is returned to: the same one, still open
back_in() {
  adb shell input keyevent KEYCODE_BACK   # from Android's save sheet
  on_screen "back from the save sheet" "Records kept on this phone" "$name"
  adb shell input keyevent KEYCODE_HOME
  until_so 30 "the app to go behind" behind
  in_zone "$1"
  tap_icon
  on_screen "back, in $1" "Records kept on this phone" "$name"
  until_so 90 "a backup of $2, the day in $1" offers "$2"
  adb exec-out screencap -p > "$out/day-${1#*/}.png"
  same_process "back, in $1"
  [ "$(readies)" = "$opened" ] || fail "the engine was opened again for another time zone"
}
back_in Asia/Tokyo "$next"
back_in America/New_York "$evening"
adb shell input keyevent KEYCODE_BACK
lacks "$log" "time zone isn't known" || fail "Python doesn't know the phone's time zone"

versions=$(grep -oE 'Python 3\.[0-9.]+, SQLite .*' "$log" | tail -1) || fail "the engine's versions aren't in the log"
{ echo; echo "$versions"; } | tee -a "$summary"
no_crash
echo OK
