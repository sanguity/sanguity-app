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
password=snorvik47quelbast83dromple   # words that no line of Android's own has
secret=$(sed -E 's/[0-9]+/|/g' <<<"$password")
home="There are no records here yet"   # the Overview, of records with nothing in them
kept=/data/data/$app/files/sanguity          # the engine's folders
key=/data/data/$app/no_backup/data-key       # the key to them, wrapped

# ---------------------------------------------------------------- the lock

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
stop() {
  adb shell am force-stop $app
  until_so 30 "the process to stop" gone
}

# ---------------------------------------------------------------- Android's own sheets

remove_task() {
  local id
  id=$(adb shell am stack list | tr -d '\r' | awk -v app="$app/" '/(Stack|Task) id=/ {split($2, part, "="); id = part[2]} index($0, app) {print id}')
  [ -n "$id" ] || fail "no task of the app"
  adb shell am stack remove "$id"
}
files() { adb shell "cd /sdcard/Download && stat -c '%s %n' * 2>/dev/null || true" | tr -d '\r'; }
same_files() { [ "$(files)" = "$1" ]; }
# From the save sheet: Save, and what has to come of it. $file is the backup's name, and $today its day as the app says it
save_there() {
  local before new
  before=$(files)
  today=$(adb shell "date '+%b %-d, %Y'" | tr -d '\r')
  file=Sanguity-backup-$(adb shell date +%Y-%m-%d | tr -d '\r').sanguity
  press "$save_button"
  until_so 60 "\"Backup: saved on $today\", and \"Saved on\"" mentions "\"Backup: saved on $today\"" "\"Saved on $today\\."
  saved=$(files)
  echo "In Downloads: $saved"
  new=$(grep -vxF -- "$before" <<<"$saved" || true)
  [[ "$new" =~ ^[1-9][0-9]*\ $file$ ]] || fail "what's new in Downloads isn't just $file with something in it"
  [ "$(adb shell "tail -c 8 /sdcard/Download/$file")" = SGPHONE2 ] || fail "$file isn't a whole backup"
}

# ---------------------------------------------------------------- bringing a backup back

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
left_behind() {
  local what=
  ! there $kept/tmp/incoming.sanguity || what="$what the file,"
  ! there $kept/data.restoring || what="$what a restore under way,"
  ! there $kept/data.restoring/ready.json || what="$what whole,"
  ! there $key || what="$what its key kept,"
  ! there $kept/data/ready.json || what="$what in place but not opened yet,"
  echo "${what:- nothing}"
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
    mentions "\"Backup: saved on $today\"" '"Your last backup may not have been saved\.'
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
until_so 30 "the day of the backup it came from, $today" mentions "\"Backup: saved on $today\""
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
until_so 30 "the day of the backup it came from, $today" mentions "\"Backup: saved on $today\""

step "Everything in a file"
adb shell input keyevent KEYCODE_BACK   # to More's list
press '"Export"'
until_so 60 "the page to say who can read the file" mentions '"Export Ben[^"]*s records"' 'Anyone with this file can read'
picture export
before=$(files)
press '"Export Ben[^"]*s records"'
until_so 120 "Android's save sheet" mentions 'package="[^"]*documentsui"' "$save_button"
press "$save_button"
until_so 60 "\"The file is saved.\"" says "The file is saved."
new=$(files | grep -vxF -- "$before" || true)
[[ "$new" =~ ^[1-9][0-9]*\ (sanguity-ben-[0-9]+\.zip)$ ]] || fail "what's new in Downloads isn't just the export with something in it"
export_file=${BASH_REMATCH[1]}
[ "$(adb shell "head -c 2 /sdcard/Download/$export_file")" = PK ] || fail "$export_file isn't a zip file"
! there "$kept/tmp/export/$export_file" || fail "the app still has its own copy of the export"
adb shell input keyevent KEYCODE_BACK
press '"Backups"'
on_backups

step "A password for the backups"
password_is() { until_so 30 "the password's switch to be ${2:-as it was} ($1)" mentions "content-desc=\"Add a password[^>]* checked=\"$1\""; }
press 'content-desc="Add a password'
no_pin
on_backups
password_is false
lacks "$screen" -F 'EditText' || fail "a password can be added without the PIN"
until_so 30 "the page to say who can read a backup, as no password was added" says "$anyone"
private=yes
press 'content-desc="Add a password'
type_pin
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
until_so 30 "the day of the backup it came from, $today" mentions "\"Backup: saved on $today\""
until_so 30 "the page to say that new backups open only with the password" says "$only_with"
# A quick trip to the start screen, and the app switcher opened from the app itself, which shows the app as it is: Android
# hides the app in neither, or not in time. What the switcher shows then has to be what it shows of the page about backups
switcher() {   # switcher <file>: the screen's bare pixels
  adb shell input keyevent KEYCODE_APP_SWITCH
  sleep 3
  adb exec-out screencap > "$1"
  tap_icon
}
seen=$(mktemp -d)
switcher "$seen/page"
on_backups
for way in home switcher; do
  press '"Show my password"'
  type_pin
  until_so 30 "the password that opened the backup" says "$password"
  if [ $way = home ]; then
    adb shell input keyevent KEYCODE_HOME
    until_so 30 "the app to go behind" behind
    tap_icon
  else
    switcher "$seen/password"
  fi
  on_backups
  lacks "$screen" -iE "$secret" || fail "the password is still there after leaving it ($way)"
done
python3 -I - "$seen/page" "$seen/password" <<'PY' || fail "the app switcher shows another page than the one about backups, once the password was shown"
import struct, sys
one, two = (open(path, "rb").read() for path in sys.argv[1:])
wide, high = struct.unpack("<II", one[:8])
start = len(one) - wide * high * 4 + wide * 4 * (high // 20)   # below the clock
assert len(one) == len(two) and start > 0
other = sum(one[i:i + 4] != two[i:i + 4] for i in range(start, len(one), 4)) / (wide * high)
print(f"The app switcher over the page about backups, and where the password was shown: {other:.2%} differs")
sys.exit(other > 0.01)
PY
rm -r "$seen"
private=

step "The password turned off"
turn_off() {
  press 'content-desc="Add a password'
  until_so 30 "the app to ask whether to turn it off" mentions 'Turn off the password\?'
  sleep 2   # until then a tap could be the switch's, once more
  press '"Turn it off"'
}
turn_off
no_pin
on_backups
password_is true
until_so 30 "new backups to open only with the password still, without the PIN" says "$only_with"
turn_off
type_pin
password_is false off
until_so 30 "the page to say who can read a backup, as the password is off" says "$anyone"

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
# But for Android's own lines about a file that's saved in Downloads, Android 9's of each and a newer one's of some: the
# person's name is in the export's
ours=$(mktemp)
LC_ALL=C grep -avE "MediaScannerReceiver: .*/Download/$export_file\$|MediaProvider: Identical paths /storage/emulated/0/Download/$export_file; not moving\$" "$log" > "$ours"
lacks "$ours" -iwF "$name" || fail "the log has the name"
rm "$ours"
echo OK
