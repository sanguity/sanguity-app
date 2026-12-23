#!/usr/bin/env bash
# Runs the app on the simulated Android phone adb is connected to, in flight mode: first the tests in integration_test/,
# then the release app, opened in the ways a person opens it. Not for a phone of your own: any copy of the app on it goes
# first, with its records, and flight mode and a few settings stay changed.
# Usage: bash scripts/test_android.sh <release apk>     (the engine fetched, and packaged for Android)
# Leaves the phone's log and a picture of each opening in out/, and the figures in $GITHUB_STEP_SUMMARY.
set -euo pipefail
apk=${1:?Usage: $0 <release apk>}
cd "$(dirname "$0")/.."
app=com.sanguity.app
name=Ben              # adb can't type an accent
out=out; log=$out/logcat.txt
summary=${GITHUB_STEP_SUMMARY:-/dev/null}
mkdir -p $out

fail() {
  echo "FAIL: $*" >&2
  adb exec-out screencap -p > $out/failed.png || true
  echo "The app's last lines in the phone's log:" >&2
  grep -E " (flutter|flet.python|E AndroidRuntime|F libc|F DEBUG|ActivityManager) *: " "$log" 2>/dev/null | tail -40 >&2 || true
  exit 1
}
# Every adb command has a limit: $limit, or 60 s. One that's hung can't be waited for by until_so.
# In the foreground: put behind, as timeout does by itself, adb stops where it reads the terminal
adb() {
  local status=0
  timeout --foreground "${limit:-60}" adb "$@" || status=$?
  [ $status != 124 ] || echo "FAIL: waited ${limit:-60} s for: adb $*" >&2
  return $status
}
# until_so <seconds> <what for> <command...>: waits until the command succeeds
until_so() {
  local end=$((SECONDS + $1)) seconds=$1 what=$2; shift 2
  until "$@"; do
    [ $SECONDS -lt $end ] || fail "waited $seconds s for $what"
    sleep 0.5
  done
}

readies() { grep -c 'flutter *: sanguity: ready' "$log" || true; }
more_readies_than() { [ "$(readies)" -gt "$1" ]; }
process() { adb shell "pidof $app || true" | tr -d '\r'; }
gone() { local now; now=$(process) && [ -z "$now" ]; }
# (No grep -q at the end of a pipe: it stops reading early, and pipefail then calls that a failure.)
in_front() { adb shell dumpsys activity activities | grep "ResumedActivity.* $app/" >/dev/null; }
behind() { local now; now=$(adb shell dumpsys activity activities) && ! grep -q "ResumedActivity.* $app/" <<<"$now"; }
# What the screen says, as a screen reader gets it, on one line per part. The last one goes first: uiautomator says it's
# done when it isn't, and that one would be read again
look() { adb shell "rm -f /sdcard/screen.xml; uiautomator dump /sdcard/screen.xml >/dev/null 2>&1 && cat /sdcard/screen.xml" 2>/dev/null \
  | sed 's/></>\n</g' > $out/screen.xml || true; }
says() {
  look
  if grep -q 'id/aerr_close' $out/screen.xml; then   # a box from before they were hidden (below), so not about our app
    tap 'id/aerr_close' || true
    return 1
  fi
  local text; for text in "$@"; do grep -qF "\"$text\"" $out/screen.xml || return 1; done
}
# tap <pattern>: the middle of the first part of the screen that has it
tap() {
  local box
  look
  box=$(grep -m1 -E "$1" $out/screen.xml | sed -nE 's/.*bounds="\[([0-9]+),([0-9]+)\]\[([0-9]+),([0-9]+)\]".*/\1 \2 \3 \4/p')
  [ -n "$box" ] || return 1
  # shellcheck disable=SC2086
  set -- $box
  adb shell input tap $((($1 + $3) / 2)) $((($2 + $4) / 2))
}

opened=0
# The app's icon is tapped; $since is the phone's own time then
tap_icon() {
  since=$(adb shell "date +%s.%N; am start -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -n $app/.MainActivity >/dev/null" | tr -d '\r')
}
# opening <what it is> <the texts that prove it...>: from tap_icon until ready, then the screen; prints the figures
opening() {
  local what=$1 at; shift
  until_so 90 "\"sanguity: ready\" ($what)" more_readies_than "$opened"
  opened=$((opened + 1))
  at=$(grep 'flutter *: sanguity: ready' "$log" | sed -n "${opened}p" | awk '{print $1}')
  on_screen "$what" "$@"
  figures "$what" "$at"
}
figures() {
  local what=$1 at=$2 seconds memory
  seconds=$(awk -v a="$since" -v b="$at" 'BEGIN {printf "%.1f", b - a}')
  memory=$(adb shell dumpsys meminfo $app | sed -nE 's/.*TOTAL PSS: *([0-9]+).*/\1/p')
  [ -n "$memory" ] || fail "no memory figure ($what)"
  echo "| Android: $what | $seconds | $((memory / 1024)) |" | tee -a "$summary"
}
pictures=0
on_screen() {
  local what=$1; shift
  until_so 60 "the screen to say: $* ($what)" says "$@"
  pictures=$((pictures + 1))
  adb exec-out screencap -p > "$out/$pictures.png"
}
same_process() { [ "$(process)" = "$pid" ] || fail "the process was $pid and is now '$(process)' ($1)"; }

adb shell cmd connectivity airplane-mode enable
[ "$(adb shell cmd connectivity airplane-mode | tr -d '\r')" = enabled ] || fail "the phone isn't in flight mode"
# A busy emulator's other apps get "isn't responding" boxes, which would cover ours. Our own faults are in the log
adb shell settings put global hide_error_dialogs 1
adb uninstall $app >/dev/null 2>&1 || true
adb logcat -c
(exec adb logcat -v epoch) > "$log" & logging=$!
trap 'kill $logging 2>/dev/null || true' EXIT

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

versions=$(grep -oE 'Python 3\.[0-9.]+, SQLite .*' "$log" | tail -1) || fail "the engine's versions aren't in the log"
{ echo; echo "$versions"; } | tee -a "$summary"
if grep -iE 'FATAL|AndroidRuntime|Unhandled Exception|ANR in|DEBUG *: .*>>>' "$log" | grep -E "om\.sanguity\.app|flutter *: "; then
  fail "the app crashed: see the lines above"
fi
echo OK
