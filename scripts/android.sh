# shellcheck shell=bash
# What the scripts for the simulated Android phone share: waiting, reading its screen, tapping, and the phone made ready.
# Sourced from the repository's root. Leaves the phone's log and pictures in out/.
app=com.sanguity.app
out=out; log=$out/logcat.txt
summary=${GITHUB_STEP_SUMMARY:-/dev/null}
mkdir -p $out
screen=$(mktemp)      # what the screen says. Not in out/, which anyone can get from GitHub: it may be the backup's password
secret=               # a pattern for the parts of the backup's password, where a script has one: never in what's printed
private=              # set while the screen may show the password: no picture is taken then

fail() {
  echo "FAIL: $*" >&2
  echo "The screen says:" >&2
  look
  on_the_screen >&2
  [ -n "$private" ] || adb exec-out screencap -p > $out/failed.png || true
  echo "What went wrong in the app, by its own words (lib/log.dart, python/phone_host/):" >&2
  what_broke | without_secret >&2 || true
  echo "The app's last lines in the phone's log:" >&2
  grep -E " (flutter|flet.python|sanguity|E AndroidRuntime|F libc|F DEBUG|ActivityManager) *: " "$log" 2>/dev/null | tail -40 | without_secret >&2 || true
  exit 1
}
# The kinds of errors and the lines of code they went through. Apart from the rest, which can be long. The one warning is there
# at every opening
what_broke() {
  LC_ALL=C grep -aE ' E (flet\.python|sanguity) *: |flutter *: sanguity: ' "$log" \
    | grep -avE 'sanguity: ready|WARNING py\.warnings' | tail -40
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
# The screen, as a screen reader gets it, on one line per part. The last one goes first: uiautomator says it's done when it
# isn't, and that one would be read again
read_screen() {
  adb shell "rm -f /sdcard/screen.xml; uiautomator dump /sdcard/screen.xml >/dev/null 2>&1 && cat /sdcard/screen.xml" 2>/dev/null \
    | tr '\n' ' ' | sed 's/></>\n</g' > "$screen" || true
}
# Whether another app's box, that it "isn't responding" or "keeps stopping", lay over the screen: it's closed. One about our app
# fails the run
others_box() {
  grep -q 'id/aerr_close"' "$screen" || return 1
  if grep -F 'package="android"' "$screen" | grep -i sanguity >/dev/null; then
    [ -z "${ours_failed:-}" ] || return 1   # said once: fail looks at the screen again
    ours_failed=yes
    fail "Android says that the app isn't responding, or has stopped"
  fi
  echo "Closed: $(sed -nE 's/.* text="([^"]*)".*id\/alertTitle".*/\1/p' "$screen")" >&2
  ! place 'id/aerr_close"' || adb shell input tap "$x" "$y" || true
}
# What the screen says, without what lies over it and isn't ours
look() {
  read_screen
  local box; for box in 1 2 3 4 5; do
    others_box || break
    sleep 1
    read_screen
  done
  # The app never needs any. Said once: fail looks at the screen again
  if [ -z "${asked:-}" ] && grep -qE 'package="[^"]*(permissioncontroller|packageinstaller)"' "$screen"; then
    asked=yes
    fail "Android asks whether to allow the app something"
  fi
  # A password manager's offer to save the password is turned down, and whoever looked looks again
  if grep -q 'id/autofill_save_no"' "$screen"; then
    ! place 'id/autofill_save_no"' || adb shell input tap "$x" "$y" || true
    : > "$screen"
  fi
}
# What comes in, without the parts of the password
without_secret() { if [ -n "$secret" ]; then LC_ALL=C sed -E "s/($secret)[0-9]*/(the password)/gI"; else cat; fi; }
# lacks <file> <grep's options and pattern...>: whether none of it is there. Only grep's own 1 says so: a file that couldn't be
# searched fails. (By bytes, as a log can hold some that are no text)
lacks() {
  local file=$1 status=0; shift
  LC_ALL=C grep -qa "$@" "$file" || status=$?
  [ $status -le 1 ] || fail "$file couldn't be searched"
  [ $status = 1 ]
}
# What the last look saw, for people to read
on_the_screen() {
  sed -nE 's/.* text="([^"]*)".* content-desc="([^"]*)".*/\1\n\2/p' "$screen" | sed '/^$/d' | without_secret | sed 's/^/  /'
}
# (whose records they are is said by the button with their initial, which also says what a tap on it does)
says() {
  look
  local text; for text in "$@"; do
    grep -qF -e "\"$text\"" -e "\"$text, whose records these are. Opens people and settings.\"" "$screen" || return 1
  done
}
# mentions <pattern...>: whether the screen has them all
mentions() {
  look
  local pattern; for pattern in "$@"; do grep -qE "$pattern" "$screen" || return 1; done
}
# find_part <pattern> [which]: $x and $y are the middle of the first part of the screen that has it, or of the second...
find_part() { look; place "$@"; }
# place: as find_part, on the screen as it was at the last look
place() {
  local box
  box=$(grep -E "$1" "$screen" | sed -n "${2:-1}p" | sed -nE 's/.*bounds="\[([0-9]+),([0-9]+)\]\[([0-9]+),([0-9]+)\]".*/\1 \2 \3 \4/p')
  [ -n "$box" ] || return 1
  # shellcheck disable=SC2086
  set -- $box
  x=$((($1 + $3) / 2)) y=$((($2 + $4) / 2))
}
initial='"[^"]+, whose records these are\. Opens people and settings\."'   # the button with it, at the top
# foot <Today or Records>: that one of the two places at the foot. The words are elsewhere on the screen too, but take no tap there
foot() { echo "(text|content-desc)=\"$1\"[^>]* clickable=\"true\""; }
tap() { find_part "$@" && adb shell input tap "$x" "$y"; }

# ---------------------------------------------------------------- the phone's own lock

pin=1234
# The phone's own, where the PIN goes: a field, or, in Android 17, only keys under the words the app gives it. Never one of
# the app's own parts, whose fields for a password look the same
prompt='password="true"|"Unlock Sanguity"'
# on_theirs <pattern>: whether a part of the screen that isn't the app's had it at the last look
on_theirs() { grep -vF "package=\"$app\"" "$screen" | grep -E "$1" >/dev/null; }
asks_pin() { look; on_theirs "$prompt"; }
no_prompt() { look; [ -s "$screen" ] && ! on_theirs "$prompt"; }
pin_goes_in() { look; on_theirs 'password="true"|(text|content-desc)="1"'; }
type_pin() {
  local digit
  until_so 60 "Android to ask for the PIN" asks_pin
  until_so 30 "a field or keys for the PIN" pin_goes_in
  sleep 1
  if on_theirs 'password="true"'; then
    adb shell input text $pin
    adb shell input keyevent KEYCODE_ENTER
  else
    for digit in $(fold -w1 <<<$pin) Enter; do until_so 30 "the PIN's key $digit" tap "(text|content-desc)=\"$digit\""; done
  fi
  until_so 30 "Android's prompt to go" no_prompt
}
# Android's prompt answered with no PIN: more than one Back may be due, as the first can go to the keyboard
no_pin() {
  until_so 60 "Android to ask for the PIN" asks_pin
  until_so 30 "Android's prompt to go, without the PIN" no_pin_now
}
no_pin_now() {
  if asks_pin; then adb shell input keyevent KEYCODE_BACK; sleep 2; return 1; fi
  no_prompt
}
# An Android that's still starting, whatever it says, brings up its lock screen once there's a PIN, and that covers the app.
# The PIN is then taken away and set again
has_pin() {
  settled || return 1
  adb shell locksettings set-pin $pin
  sleep 5
  if no_lock_screen; then return 0; fi
  adb shell locksettings clear --old $pin
  return 1
}

# there <file of the app's>: asked as root, so only on an emulator without Google Play
there() { [ "$(adb shell "su 0 sh -c '[ -e $1 ] && echo yes || echo no'" | tr -d '\r')" = yes ]; }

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
  memory=$(adb shell dumpsys meminfo $app | sed -nE 's/^ *TOTAL( PSS)?: *([0-9]+).*/\2/p')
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

offline() { local net; net=$(adb shell dumpsys connectivity) && grep -q 'Active default network: none' <<<"$net"; }
no_lock_screen() { local now; now=$(adb shell dumpsys activity activities) && ! grep -q 'mKeyguardShowing=true' <<<"$now"; }
# Whether the phone is done starting, and its own lock screen gone. That one can come up late, and would cover the app
settled() {
  [ "$(adb shell am get-started-user-state 0 | tr -d '\r')" = RUNNING_UNLOCKED ] || return 1
  adb shell wm dismiss-keyguard
  no_lock_screen
}
# Its shared storage can come later still: until then no file can be put in Downloads
has_storage() { adb shell 'touch /sdcard/Download/.there && rm /sdcard/Download/.there' >/dev/null 2>&1; }
# Flight mode, no copy of the app, and the phone's log on its way to out/
begin() {
  until_so 120 "the phone to be done starting" settled
  until_so 120 "the phone's storage" has_storage
  if [ "$(adb shell getprop ro.build.version.sdk | tr -d '\r')" -ge 30 ]; then
    adb shell cmd connectivity airplane-mode enable
    [ "$(adb shell cmd connectivity airplane-mode | tr -d '\r')" = enabled ] || fail "the phone isn't in flight mode"
  else   # it has no such command
    adb shell settings put global airplane_mode_on 1
    adb shell su 0 am broadcast -a android.intent.action.AIRPLANE_MODE --ez state true >/dev/null
    until_so 30 "flight mode" offline
  fi
  # A busy emulator's other apps get "isn't responding" boxes, which would cover ours. None comes from here on, and one that's
  # there already is closed by look. Our own faults are in the log all the same, for no_crash
  adb shell settings put global hide_error_dialogs 1
  look
  adb uninstall $app >/dev/null 2>&1 || true
  adb logcat -c
  : > "$log"
  follow_log
  trap ended EXIT
}
follow_log() {
  # Without the lines this script causes itself: uiautomator logs parts of the screen, whatever they say, and Android 17's
  # adbd each command it's sent, with what it types
  (exec adb logcat -v epoch '*:V' AccessibilityNodeInfoDumper:S adbd:S) >> "$log" & logging=$!
}
# However the script ends, unless it's killed outright, out/ goes to GitHub: never with a log that has the password, or
# that couldn't be searched for it
ended() {
  local status=0 why="has the backup's password"
  kill "$logging" 2>/dev/null || true
  for _ in {1..20}; do kill -0 "$logging" 2>/dev/null || break; sleep 0.5; done   # it may still write
  rm -f "$screen"
  [ -n "$secret" ] && [ -e "$log" ] || return 0
  LC_ALL=C grep -qaiE "$secret" "$log" || status=$?
  [ $status != 1 ] || return 0
  [ $status = 0 ] || why="couldn't be searched for the backup's password"
  rm -f "$log"
  echo "FAIL: the phone's log $why, so it was deleted" >&2
  exit 1
}

# in_zone <zone>: the phone goes there, by its name
in_zone() {
  zone_is() { [ "$(adb shell getprop persist.sys.timezone | tr -d '\r')" = "$1" ]; }
  adb shell settings put global auto_time_zone 0
  adb shell su 0 cmd alarm set-timezone "$1" >/dev/null || true
  zone_is "$1" || adb shell su 0 setprop persist.sys.timezone "$1"   # an older Android: for the apps started after it
  zone_is "$1" || fail "the phone's time zone isn't $1"
}

# no_crash [--tried]: nor did anything ask for the network. --tried: but for the test that does on purpose
no_crash() {
  if grep -iE 'FATAL|AndroidRuntime|Unhandled Exception|ANR in|DEBUG *: .*>>>' "$log" | grep -E "om\.sanguity\.app|flutter *: "; then
    fail "the app crashed: see the lines above"
  fi
  python3 -I scripts/network_log.py "$@" "$log" || fail "the app needs the network, which it doesn't get: see the line above"
}

# ---------------------------------------------------------------- the scripts that use the release app as a person does

step() { echo; echo "== $*"; }
picture() { adb exec-out screencap -p > "$out/$1.png"; }
keyboard_up() { local now; now=$(adb shell dumpsys input_method) && grep -q 'mInputShown=true' <<<"$now"; }
# (Back would leave the page if no keyboard were up)
hide_keyboard() {
  keyboard_up || return 0
  adb shell input keyevent KEYCODE_BACK
  sleep 1
}
# press <pattern>: taps it once it's on the screen, further down the page too
press() { until_so 60 "$1 on the screen" press_now "$1"; }
press_now() {
  tap "$1" && return
  if keyboard_up; then hide_keyboard; else adb shell input swipe 500 1500 500 900 300; fi
  return 1
}
# type_in <which field> <text without spaces>: the text is never said, not even by an adb that hangs
type_in() {
  until_so 30 "text field $1" tap 'class="android.widget.EditText"' "$1"
  sleep 1
  adb shell input text "$2" 2>/dev/null || fail "couldn't type in text field $1"
}

# Locked, as a screen reader gets it: Android's prompt is cancelled, as only the window in front is read. More than one Back
# may be due, as the first can go to the keyboard
cancel() {
  if asks_pin; then adb shell input keyevent KEYCODE_BACK; sleep 1; return 1; fi
  grep -q '"Sanguity is locked"' "$screen" && grep -q '"Unlock"' "$screen"
}
# Android's own sheets for files
in_sheet() { mentions 'package="[^"]*documentsui"'; }
no_sheet() { look; [ -s "$screen" ] && ! grep -qE 'package="[^"]*documentsui"' "$screen"; }
# Where <file> is in the picker, once it's in the same place twice, so that no list moves under the tap: $x and $y
find_file() {
  local was
  if ! find_part "text=\"$1\""; then
    tap 'text="Downloads"' || tap 'content-desc="Show roots"' || true
    sleep 1
    return 1
  fi
  was="$x $y"
  find_part "text=\"$1\"" && [ "$x $y" = "$was" ]
}
# Only a picker that goes has taken the tap. One that stays is tapped again, but not before it had time to go: a second tap
# would land in the app. $from is the phone's own time at the last tap
tap_file() {
  local n
  find_file "$1" || return 1
  from=$(adb shell "date +%s.%N; input tap $x $y" | tr -d '\r')
  for n in 1 2 3 4 5 6 7 8; do
    ! no_sheet || return 0
    sleep 1
  done
  echo "The picker is still there, $n looks after the tap"
  return 1
}
# From the first page to Android's own picker. The last version people had opens that by itself; from this one on a page comes before
# it, with a button. That's tapped once: a second tap could land in the picker
choose='"Choose the file"'
to_picker() {
  press '"I have a backup"'
  until_so 60 "Android's file picker, or the page before it" mentions "package=\"[^\"]*documentsui\"|$choose"
  ! place "$choose" || press "$choose"
  until_so 60 "Android's file picker" in_sheet
}
# The first page. The one before it, which the last version people had still has, begins with other words: once that version has this
# one too, those can go
first_words="Your health, in one place."
ask_welcome() { says "I have a backup" && grep -qF -e "\"$first_words\"" -e '"Welcome to Sanguity"' "$screen"; }
# start_as <name without spaces>: from the first page, somebody's first name, until it's sent. Not for the page before this one, which had
# the field on it
start_as() {
  until_so 60 "the page for the name" name_asked
  type_in 1 "$1"
  until_so 30 "the name in the field" says "$1"
  press '"Go on"'
}
name_asked() {
  mentions "What.{1,6}s your first name" 'class="android.widget.EditText"' && return
  ! place '"Get started"' || adb shell input tap "$x" "$y"
  return 1
}

# The save sheet, and what the page about backups says over the button that leads to it
anyone="Anyone with this file can read your records. Save it where only you can get to it."
only_with="New backups open only with your password."
save_button='resource-id="android:id/button1"[^>]*enabled="true"'
# To the page about backups, from Today, Records or one of the pages of Records
to_backups() {
  press "$initial"
  press '"Backups"'
  on_backups
}
on_backups() { until_so 60 "the page about backups" says "Backups" "Make a backup"; }
# From there: until Android's save sheet is in front. Where the page doesn't know who can open a new backup, the first tap
# only makes it say so
to_sheet() {
  until_so 30 "the page to say who can open a new backup, before one is made" mentions "\"($anyone|$only_with)\""
  press '"Make a backup"'
  until_so 90 "Android's save sheet" mentions 'package="[^"]*documentsui"' "$save_button"
}

# ---------------------------------------------------------------- reminders, and whose records show

# The alarms Android has for the app, and the reminders the app keeps. Only ever counted
alarms() { adb shell dumpsys alarm | { grep -oE "Alarm\{[0-9a-f]+ type 0 .* $app\}" || true; } | cut -d' ' -f1 | sort -u | wc -l; }
reminders() {   # reminders <what's asked of each, in Python: the reminder is it, the phone's time now>
  local time; time=$(adb shell date +%s | tr -d '\r')   # first: in the pipe this adb would take what's meant for Python
  adb shell "su 0 cat /data/data/$app/no_backup/reminders.json" \
    | python3 -I -c "import json, sys; now = int(sys.argv[1]) * 1000; print(sum(bool($1) for it in json.load(sys.stdin)['all']))" \
      "$time" 2>/dev/null || echo 0
}
ahead() { reminders 'it["at"] > now and not it["shown"]'; }
brought() { reminders 'it["shown"]'; }
# Two alarms for each, and there are many
all_set() { local now; now=$(ahead); [ "$now" -ge 55 ] && [ "$(alarms)" = $((now * 2)) ]; }
none_set() { [ "$(alarms)" = 0 ]; }
# How many show. A tag is a reminder's; Android adds one of its own over several
records() { adb shell dumpsys notification --noredact | { grep -oE "NotificationRecord\(0x[0-9a-f]+: pkg=$app .*tag=[0-9a-f]{16}\b" || true; } | cut -d: -f1 | sort -u; }
shown() { records | wc -l; }
show() { [ "$(shown)" = "$1" ]; }
# clock_is <time>: on $day, in $zone
clock_is() { adb shell su 0 date "@$(TZ=$zone date -d "$day $1" +%s)" >/dev/null; }
has_part() { says && grep -qE "$1" "$screen"; }
# whose <name> <place>: whose records show, and that this is what shows of them: Today, or a page of Records
whose() {
  until_so 90 "the records of $1" has_part "(text|content-desc)=\"$1\\b"
  until_so 30 "$2 to show" at_place "$2"
}
at_place() { look; place_shows "$1"; }
# place_shows: as at_place, on the screen as it was at the last look. A page of Records has its name at the top; Records itself
# has all the names, and the search
place_shows() {
  local tab=Records; [ "$1" != Today ] || tab=Today
  grep -qE "(text|content-desc)=\"$tab\"[^>]* selected=\"true\"" "$screen" || return 1
  [ "$1" = Today ] || { grep -qF "\"$1\"" "$screen" && ! grep -qF '"Search records"' "$screen"; }
}
close_app() {
  adb shell input keyevent KEYCODE_HOME
  until_so 30 "the app to go behind" behind
  until_so 60 "the app to be closed" closed_now
}
closed_now() { adb shell am kill $app; gone; }
