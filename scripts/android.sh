# shellcheck shell=bash
# What the scripts for the simulated Android phone share: waiting, reading its screen, tapping, and the phone made ready.
# Sourced from the repository's root. Leaves the phone's log and pictures in out/.
app=com.sanguity.app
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

# Flight mode, no copy of the app, and the phone's log on its way to out/
begin() {
  adb shell cmd connectivity airplane-mode enable
  [ "$(adb shell cmd connectivity airplane-mode | tr -d '\r')" = enabled ] || fail "the phone isn't in flight mode"
  # A busy emulator's other apps get "isn't responding" boxes, which would cover ours. Our own faults are in the log
  adb shell settings put global hide_error_dialogs 1
  adb uninstall $app >/dev/null 2>&1 || true
  adb logcat -c
  (exec adb logcat -v epoch) > "$log" & logging=$!
  trap 'kill $logging 2>/dev/null || true' EXIT
}

no_crash() {
  if grep -iE 'FATAL|AndroidRuntime|Unhandled Exception|ANR in|DEBUG *: .*>>>' "$log" | grep -E "om\.sanguity\.app|flutter *: "; then
    fail "the app crashed: see the lines above"
  fi
}
