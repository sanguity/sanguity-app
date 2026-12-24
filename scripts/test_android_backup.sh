#!/usr/bin/env bash
# On the simulated Android phone adb is connected to, in flight mode: makes a profile in the release app, checks the lock,
# saves a backup, wipes the app and brings it all back, with the app ended at the worst moments, and once more with a password
# on the backup. From outside, as a person would: by what the screen says, and by taps. Not for a phone of your own: any copy
# of the app on it goes first, with its records and all of Downloads, and its PIN, its clock and a few settings are changed.
# It needs an emulator without Google Play, whose shell can be root.
# Usage: bash scripts/test_android_backup.sh <release apk>
# Leaves the phone's log and pictures in out/, but the password in none of them.
set -euo pipefail
apk=${1:?Usage: $0 <release apk>}
cd "$(dirname "$0")/.."
# shellcheck source=scripts/android.sh
source scripts/android.sh
name=Ben              # adb can't type an accent
pin=1234
password=snorvik47quelbast83dromple   # words that no line of Android's own has
secret=$(sed -E 's/[0-9]+/|/g' <<<"$password")
home="There are no records here yet"   # the Overview, of records with nothing in them
anyone="Anyone with this file can read your records. Save it where only you can get to it."
only_with="New backups open only with your password."
kept=/data/data/$app/files/sanguity          # the engine's folders
key=/data/data/$app/no_backup/data-key       # the key to them, wrapped

step() { echo; echo "== $*"; }
picture() { adb exec-out screencap -p > "$out/$1.png"; }
# mentions <pattern...>: whether the screen has them all
mentions() {
  look
  local pattern; for pattern in "$@"; do grep -qE "$pattern" "$screen" || return 1; done
}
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

# ---------------------------------------------------------------- the lock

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
# Locked, as a screen reader gets it: Android's prompt is cancelled, as only the window in front is read
cancel() {
  if asks_pin; then adb shell input keyevent KEYCODE_BACK; sleep 1; return 1; fi
  grep -q '"Sanguity is locked"' "$screen" && grep -q '"Unlock"' "$screen"
}
# locked <what it is>: it asks, and without the PIN it shows nothing; with it, the records
locked() {
  until_so 90 "Android to ask for the PIN ($1)" asks_pin
  until_so 30 "the lock without Android's prompt ($1)" cancel
  lacks "$screen" -E "\b$name\b|$home|[Bb]ackup" || fail "locked, and yet a screen reader gets the records ($1)"
  echo "Locked: $1"
}
unlock() {
  press '"Unlock"'
  type_pin
  at_home "after the PIN"
}
at_home() { until_so 90 "$home, $name ($1)" says "$home" "$name"; }
# From the Overview to the page about backups
to_backups() {
  press "$more_tab"
  press '"Backups"'
  on_backups
}
on_backups() { until_so 60 "the page about backups" says "Backups" "Make a backup"; }
stop() {
  adb shell am force-stop $app
  until_so 30 "the process to stop" gone
}

# ---------------------------------------------------------------- Android's own sheets

in_sheet() { mentions 'package="[^"]*documentsui"'; }
no_sheet() { look; [ -s "$screen" ] && ! grep -qE 'package="[^"]*documentsui"' "$screen"; }
remove_task() {
  local id
  id=$(adb shell am stack list | tr -d '\r' | awk -v app="$app/" '/(Stack|Task) id=/ {split($2, part, "="); id = part[2]} index($0, app) {print id}')
  [ -n "$id" ] || fail "no task of the app"
  adb shell am stack remove "$id"
}
files() { adb shell "cd /sdcard/Download && stat -c '%s %n' * 2>/dev/null || true" | tr -d '\r'; }
same_files() { [ "$(files)" = "$1" ]; }
save_button='resource-id="android:id/button1"[^>]*enabled="true"'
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
# From the page about backups: until Android's save sheet is in front. Where it doesn't know who can open a new backup, the first tap only
# makes it say so
to_sheet() {
  until_so 30 "the page to say who can open a new backup, before one is made" mentions "\"($anyone|$only_with)\""
  press '"Make a backup"'
  until_so 90 "Android's save sheet" mentions 'package="[^"]*documentsui"' "$save_button"
}
# From the save sheet: Save, and what has to come of it. $file is the backup's name, and $today its day; $day is that as the
# app says it: with the year once that's over, as when this runs on 31 December
save_there() {
  local before new
  before=$(files)
  today=$(adb shell "date '+%-d %B'" | tr -d '\r')
  day="$today( $(adb shell date +%Y | tr -d '\r'))?"
  file=Sanguity-backup-$(adb shell date +%Y-%m-%d | tr -d '\r').sanguity
  press "$save_button"
  until_so 60 "\"Backup: saved on $today\", and \"Saved on\"" mentions "\"Backup: saved on $day\"" "\"Saved on $day\\."
  saved=$(files)
  echo "In Downloads: $saved"
  new=$(grep -vxF -- "$before" <<<"$saved" || true)
  [[ "$new" =~ ^[1-9][0-9]*\ $file$ ]] || fail "what's new in Downloads isn't just $file with something in it"
  [ "$(adb shell "tail -c 8 /sdcard/Download/$file")" = SGPHONE2 ] || fail "$file isn't a whole backup"
}

# ---------------------------------------------------------------- bringing a backup back

# From Welcome: one tap, and Android's own picker is there
to_picker() {
  press '"I have a backup"'
  until_so 60 "Android's file picker" in_sheet
}
ask_welcome() { says "Welcome to Sanguity" "I have a backup"; }

ended_or_picking() { gone || in_sheet; }
# The app ended as a phone short on memory does it, the moment <condition> is true after the tap on the file. $x and $y: where
# the file is. The phone itself watches for it, as root: adb is too slow. The app's process is known before the tap, for it's
# there behind the picker, and another one would be too late. False if the tap did nothing, and so nothing was ended
cut_when() {
  local pid
  pid=$(process)
  [ -n "$pid" ] || fail "Android ended the app behind the picker by itself"
  limit=120 adb shell "su 0 sh -c '
    cut() {
      until [ $1 ]; do [ \$SECONDS -lt 90 ] || exit 1; done
      kill -9 $pid
      am force-stop $app
    }
    cut & input tap $x $y; wait'"
  until_so 30 "the app to be ended, or the picker to be there still" ended_or_picking
  gone && return
  remove_task                  # stopping the app would leave the picker in front
  until_so 30 "the picker to go" no_sheet
  stop
  return 1
}
# cut_short <condition>: the same, from the welcome on. A tap that did nothing shows nothing of the moment, so it's made again
cut_short() {
  local n
  for n in 1 2 3; do
    until_so 90 "the welcome" ask_welcome
    to_picker
    until_so 60 "$file in Android's file picker" find_file "$file"
    ! cut_when "$1" || return 0
    echo "Tap $n on the file did nothing, and nothing was ended"
    tap_icon
  done
  fail "three taps on the file in Android's picker did nothing"
}
there() { [ "$(adb shell "su 0 sh -c '[ -e $1 ] && echo yes || echo no'" | tr -d '\r')" = yes ]; }
left_behind() {
  local what=
  ! there $kept/tmp/incoming.sanguity || what="$what the file,"
  ! there $kept/data.restoring || what="$what a restore under way,"
  ! there $kept/data.restoring/ready.json || what="$what whole,"
  ! there $key || what="$what its key kept,"
  ! there $kept/data/ready.json || what="$what in place but not opened yet,"
  echo "${what:- nothing}"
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

# ================================================================

begin
[ "$(adb shell su 0 id -u | tr -d '\r')" = 0 ] || fail "this phone's shell can't be root"
adb shell svc power stayon true
adb shell settings put system screen_off_timeout 1800000
adb shell settings put global auto_time 0
adb shell "rm -rf /sdcard/Download/*"
until_so 120 "a PIN, without Android's own lock screen" has_pin
limit=300 adb install "$apk"
echo "Android $(adb shell getprop ro.build.version.release | tr -d '\r')"

step "A profile, and the lock at the next opening"
tap_icon
until_so 90 "the welcome" ask_welcome
type_in 1 $name
until_so 30 "the name in the field" says "$name"
press '"Start"'
at_home "just made"
until_so 30 "\"Backup: none yet\"" mentions '"Backup: none yet"'
stop
tap_icon
until_so 90 "Android to ask for the PIN" asks_pin
picture prompt
echo "Android's prompt says:"; on_the_screen
locked "a new opening"
picture locked
unlock

step "Away for a while"
adb shell input keyevent KEYCODE_HOME
until_so 30 "the app to go behind" behind
sleep 5
tap_icon
at_home "after 5 s away, without the PIN"
adb shell input keyevent KEYCODE_HOME
until_so 30 "the app to go behind" behind
sleep 65
tap_icon
locked "after 65 s away"
unlock

step "The app switcher: pictures for people to look at"
picture home
adb shell input keyevent KEYCODE_APP_SWITCH
sleep 3
picture switcher
adb shell input keyevent KEYCODE_HOME
until_so 30 "the app to go behind" behind
sleep 1
adb shell input keyevent KEYCODE_APP_SWITCH
sleep 3
picture switcher-from-the-start-screen
tap_icon
at_home "after the app switcher"

step "A backup"
to_backups
until_so 30 "the page to say who can read a backup" says "$anyone"
to_sheet
picture save-sheet
echo "Android's save sheet says:"; on_the_screen
save_there

step "The app ended while Android's save sheet is open, a day later"
adb shell su 0 date "@$(($(adb shell date +%s | tr -d '\r') + 86400))"
tomorrow=$(adb shell date +%Y-%m-%d | tr -d '\r')
[[ "$file" != *"$tomorrow"* ]] || fail "the phone's clock didn't go on"
to_sheet
adb shell am kill $app
until_so 30 "the app to be ended behind the sheet" gone
until_so 30 "the sheet to stay, though the app is gone" in_sheet
# Android makes the file, starts the app anew and hands it over, and nobody waits for it any more
until_so 30 "Save in the sheet" find_part "$save_button"
seen=$(adb shell "input tap $x $y; n=0; while [ \$n -lt 200 ]; do stat -c '%s %n' /sdcard/Download/*$tomorrow* 2>/dev/null; n=\$((n+1)); sleep 0.05; done" | tr -d '\r' | sort | uniq -c)
echo "What Android put there, and how often it was seen: ${seen:-nothing}"
[ -n "$seen" ] || fail "Android never made the file, so this shows nothing"
not_saved() {
  at_home "$1"
  to_backups
  until_so 30 "the page to say that the last backup may not have been saved, and still the first one's day, $today ($1)" \
    mentions "\"Backup: saved on $day\"" '"Your last backup may not have been saved\.'
  lacks "$screen" -F '"Saved on' || fail "the page says that a backup was saved ($1)"
}
locked "ended behind the sheet, then Save"
unlock
not_saved "ended behind the sheet, then Save"
until_so 30 "the empty file to go" same_files "$saved"
to_sheet
adb shell am kill $app
until_so 30 "the app to be ended behind the sheet" gone
remove_task                    # as by a swipe in the app switcher, and the sheet with it
until_so 30 "the sheet to go" no_sheet
tap_icon
locked "ended, and its sheet too"
unlock
not_saved "ended, and its sheet too"
same_files "$saved" || fail "in Downloads there's now: $(files)"

step "Wiped, and brought back"
adb shell pm clear $app
tap_icon
until_so 90 "the welcome" ask_welcome
# The same with the file picker: the app is ended behind it, and nobody waits for the file that's picked
to_picker
adb shell am kill $app
until_so 30 "the app to be ended behind the picker" gone
until_so 120 "$file to be picked" tap_file "$file"
until_so 90 "the welcome, after the app was ended behind the picker" ask_welcome
opened=$(readies)
to_picker
until_so 120 "$file to be picked" tap_file "$file"
at_home "brought back"   # with nothing asked
until_so 30 "\"sanguity: ready\"" more_readies_than "$opened"
ready=$(grep 'flutter *: sanguity: ready' "$log" | tail -1 | awk '{print $1}')
awk -v a="$from" -v b="$ready" 'BEGIN {printf "Brought back in %.1f s, from the tap on the file\n", b - a}' | tee -a "$summary"
to_backups
until_so 30 "the day of the backup it came from, $today" mentions "\"Backup: saved on $day\""
until_so 30 "the page to say who can read a backup, as there's no password" says "$anyone"
stop
tap_icon
locked "the records that were brought back"
unlock

step "The app ended while its backup is brought back"
# in_time <condition> <what it left>: whether it left what it should, or got further before it was ended
in_time() {
  case $1 in
    *restoring) [[ "$2" == *"under way"* && "$2" != *whole* ]] ;;
    *json) [[ "$2" == *whole* && "$2" != *key* ]] ;;
    *) [[ "$2" == *key* && ("$2" == *whole* || "$2" == *"in place"*) ]] ;;
  esac
}
# next_opening: whatever a stop left, what's there next is the welcome or, once the key is kept, all of the records, locked
next_opening() {
  if there $key; then
    tap_icon
    locked "ended while a backup was brought back"
    unlock
  else
    tap_icon
    until_so 90 "the welcome, as no key was kept" ask_welcome
  fi
}
adb shell pm clear $app
tap_icon
# Half made; whole, but its key not kept; its key kept. Each is over in a moment, so one that's missed is tried again, but
# what the stop left has to be right all the same
for when in "-e $kept/data.restoring" "-e $kept/data.restoring/ready.json" "-e $key"; do
  for try in 1 2 3 4; do
    cut_short "$when"
    found=$(left_behind)
    echo "Ended as soon as [ $when ], it left:$found"
    next_opening
    ! in_time "$when" "$found" || break
    [ $try != 4 ] || fail "it was ended too late, four times"
    adb shell pm clear $app
    tap_icon
  done
done
at_home "brought back in the end"
to_backups
until_so 30 "the day of the backup it came from, $today" mentions "\"Backup: saved on $day\""

step "A password for the backups"
private=yes
press 'content-desc="Add a password'
type_in 1 "$password"
hide_keyboard
type_in 2 "$password"
hide_keyboard
until_so 30 "the page with the fields" mentions 'EditText' '"Save"'
lacks "$screen" -iE "$secret" || fail "the password can be read while it's typed"
press '"Save"'
until_so 90 "the page to say that new backups open only with the password" says "Backups" "$only_with"
until_so 30 "the switch to be on" mentions 'content-desc="Add a password"[^>]* checked="true"'
private=
picture password-on
open_file=$file
to_sheet
save_there
[ "$file" != "$open_file" ] || fail "the backup with a password has the other one's name"

step "Wiped, and brought back with the password"
adb shell pm clear $app
tap_icon
until_so 90 "the welcome" ask_welcome
to_picker
until_so 120 "$file to be picked" tap_file "$file"
until_so 60 "the app to ask for the password" says "This backup has a password" "Open the backup"
picture password-asked
private=yes
wrong=${password}x
type_in 1 "$wrong"
hide_keyboard
press '"Open the backup"'
until_so 90 "the wrong password to be refused" mentions '"That password doesn.{1,6}t open this backup\.'
lacks "$screen" -iE "$secret" || fail "the password can be read while it's hidden"
press '"Show what you typed"'
until_so 30 "the refused password to be in the field still" says "$wrong"
until_so 30 "the field for the password" tap 'class="android.widget.EditText"'
sleep 1
adb shell input keyevent KEYCODE_MOVE_END KEYCODE_DEL
until_so 30 "the mended password in the field" says "$password"
hide_keyboard
opened=$(readies)
press '"Open the backup"'
at_home "brought back with the password"
until_so 30 "\"sanguity: ready\"" more_readies_than "$opened"
to_backups
until_so 30 "the day of the backup it came from, $today" mentions "\"Backup: saved on $day\""
until_so 30 "the page to say that new backups open only with the password" says "$only_with"
press '"Show my password"'
type_pin
until_so 30 "the password that opened the backup" says "$password"
adb shell input keyevent KEYCODE_HOME
until_so 30 "the app to go behind" behind
sleep 1
tap_icon
on_backups
lacks "$screen" -iE "$secret" || fail "the password is still there after leaving it"
private=

step "Without a screen lock"
stop
opened=$(readies)
adb shell locksettings clear --old $pin
tap_icon
at_home "without a PIN"
until_so 30 "\"sanguity: ready\"" more_readies_than "$opened"   # so the log goes on after all that was typed
until_so 30 "the line about the phone without a screen lock" \
  mentions '"This phone has no screen lock, so anyone holding it can open these records\.'
picture no-screen-lock

step "The phone's log"
# The password, in one piece or in parts, is in nobody's lines
if ! lacks "$log" -iE "$secret"; then
  LC_ALL=C grep -aiE -m 3 "$secret" "$log" | without_secret | cut -c1-400 || true
  fail "the phone's log has the backup's password"   # ended deletes it
fi
if grep -E 'REQUEST_PERMISSIONS|GrantPermissionsActivity' "$log" | grep START; then fail "Android asked whether to allow something"; fi
no_crash
lacks "$log" -iwF "$name" || fail "the log has the name"
echo OK
