#!/usr/bin/env bash
# On the simulated Android phone adb is connected to, in flight mode: makes a profile in the release app, checks the lock,
# saves a backup, wipes the app and brings it all back, with the app ended at the worst moments. From outside, as a person
# would: by what the screen says, and by taps. Not for a phone of your own: any copy of the app on it goes first, with its
# records and all of Downloads, and its PIN, its clock and a few settings are changed. It needs an emulator without
# Google Play, whose shell can be root.
# Usage: bash scripts/test_android_backup.sh <release apk>
# Leaves the phone's log and pictures in out/, but none of the recovery phrase.
set -euo pipefail
apk=${1:?Usage: $0 <release apk>}
cd "$(dirname "$0")/.."
# shellcheck source=scripts/android.sh
source scripts/android.sh
name=Ben              # adb can't type an accent
pin=1234
home="Records kept on this phone"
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
# type_in <which field> <text, spaces as %s>: the text is never said, not even by an adb that hangs
type_in() {
  until_so 30 "text field $1" tap 'class="android.widget.EditText"' "$1"
  sleep 1
  adb shell input text "$2" 2>/dev/null || fail "couldn't type in text field $1"
}

# ---------------------------------------------------------------- the lock

# The phone's own, where the PIN goes: a field, or, in Android 17, only keys under the words the app gives it
prompt='password="true"|"Unlock Sanguity"'
no_prompt() { look; [ -s "$screen" ] && ! grep -qE "$prompt" "$screen"; }
type_pin() {
  local digit
  until_so 60 "Android to ask for the PIN" mentions "$prompt"
  until_so 30 "a field or keys for the PIN" mentions 'password="true"|(text|content-desc)="1"'
  sleep 1
  if grep -q 'password="true"' "$screen"; then
    adb shell input text $pin
    adb shell input keyevent KEYCODE_ENTER
  else
    for digit in $(fold -w1 <<<$pin) Enter; do until_so 30 "the PIN's key $digit" tap "(text|content-desc)=\"$digit\""; done
  fi
  until_so 30 "Android's prompt to go" no_prompt
}
# Locked, as a screen reader gets it: Android's prompt is cancelled, as only the window in front is read
cancel() {
  look
  if grep -qE "$prompt" "$screen"; then adb shell input keyevent KEYCODE_BACK; sleep 1; return 1; fi
  grep -q '"Sanguity is locked"' "$screen" && grep -q '"Unlock"' "$screen"
}
# locked <what it is>: it asks, and without the PIN it shows nothing; with it, the records
locked() {
  until_so 90 "Android to ask for the PIN ($1)" mentions "$prompt"
  until_so 30 "the lock without Android's prompt ($1)" cancel
  ! grep -qE "\b$name\b|$home|[Bb]ackup" "$screen" || fail "locked, and yet a screen reader gets the records ($1)"
  echo "Locked: $1"
}
unlock() {
  press '"Unlock"'
  type_pin
  at_home "after the PIN"
}
at_home() { until_so 90 "$home, $name ($1)" says "$home" "$name"; }
# The app's own lines in the phone's log, Kotlin's too: by its processes, which Android names as it starts them. Not
# Android's one about slow frames
own_lines() {
  awk -v app="$app/" '
    match($0, "Start proc [0-9]+:") && index($0, ":" app) {ours[substr($0, RSTART + 11, RLENGTH - 12)] = 1}
    ($2 in ours) && $5 !~ /^Choreographer/' "$log"
}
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
tap_file() {
  tap "text=\"$1\"" && return
  tap 'text="Downloads"' || tap 'content-desc="Show roots"' || true
  sleep 1
  return 1
}
# At Home, with the phrase kept: until Android's save sheet is in front
to_sheet() {
  press '"Make a backup"'
  until_so 90 "Android's save sheet" mentions 'package="[^"]*documentsui"' "$save_button"
}

# ---------------------------------------------------------------- bringing a backup back

read_words() {
  look
  mapfile -t words < <(for n in 1 2 3 4 5 6 7 8 9 10; do sed -nE "s/.*\"$n\. ([a-z-]+)\".*/\1/p" "$screen" | head -1; done)
  [ ${#words[@]} = 10 ]
}
no_words() { look; [ -s "$screen" ] && ! grep -qE '"(10|[1-9])\. ' "$screen"; }
# From Welcome: the file through Android's own picker
pick_file() {
  press '"I have a backup"'
  press '"Choose the file"'
  until_so 60 "Android's file picker" in_sheet
  until_so 60 "$1 in Android's file picker" tap_file "$1"
  until_so 60 "the field for the words" mentions '"Bring them back"'
}
typed_is() { says "$1"; }
bring_back() {
  hide_keyboard
  until_so 30 "Bring them back" find_part '"Bring them back"'
}
ask_welcome() { says "Welcome to Sanguity" "I have a backup"; }

# The app ended as a phone short on memory does it, the moment <condition> is true. $x and $y: where "Bring them back" is.
# The phone itself watches for it, as root: adb is too slow
cut_when() {
  limit=120 adb shell "su 0 sh -c '
    pid=\$(pidof $app)
    cut() {
      until [ $1 ]; do [ \$SECONDS -lt 90 ] || exit 1; done
      kill -9 \$pid
      am force-stop $app
    }
    cut & input tap $x $y; wait'"
  until_so 30 "the process to stop" gone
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

# ================================================================

begin
[ "$(adb shell su 0 id -u | tr -d '\r')" = 0 ] || fail "this phone's shell can't be root"
adb shell svc power stayon true
adb shell settings put system screen_off_timeout 1800000
adb shell settings put global auto_time 0
adb shell "rm -rf /sdcard/Download/*"
adb shell locksettings set-pin $pin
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
until_so 90 "Android to ask for the PIN" mentions "$prompt"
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
own_before=$(own_lines)
private=yes
press '"Make a backup"'
until_so 60 "the ten words" read_words
press 'I.{1,6}ve written them down'
until_so 30 "two words to be asked for" mentions '"Type words [0-9]+ and [0-9]+"'
read -r one two < <(sed -nE 's/.*"Type words ([0-9]+) and ([0-9]+)".*/\1 \2/p' "$screen" | head -1)
type_in 1 "${words[one - 1]}"
hide_keyboard
type_in 2 "${words[two - 1]}"
press '"Check"'
until_so 90 "Android's save sheet" mentions 'package="[^"]*documentsui"' "$save_button"
private=
picture save-sheet
echo "Android's save sheet says:"; on_the_screen
today=$(adb shell "date '+%-d %B'" | tr -d '\r')
# As the app says it: with the year once that's over, as when this runs on 31 December
day="$today( $(adb shell date +%Y | tr -d '\r'))?"
file=Sanguity-backup-$(adb shell date +%Y-%m-%d | tr -d '\r').sanguity
press "$save_button"
until_so 60 "\"Backup: saved on $today\", and \"Saved on\"" mentions "\"Backup: saved on $day\"" "\"Saved on $day\\."
saved=$(files)
echo "In Downloads: $saved"
[[ "$saved" =~ ^[1-9][0-9]*\ $file$ ]] || fail "in Downloads there isn't just $file with something in it"
[ "$(adb shell "tail -c 8 /sdcard/Download/$file")" = SGPHONE1 ] || fail "$file isn't a whole backup"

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
  until_so 30 "Home to say that the last backup may not have been saved, and still the first one's day, $today ($1)" \
    mentions "\"Backup: saved on $day\"" '"Your last backup may not have been saved\.'
  ! grep -q '"Saved on' "$screen" || fail "Home says that a backup was saved ($1)"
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
press '"I have a backup"'
press '"Choose the file"'
until_so 60 "Android's file picker" in_sheet
adb shell am kill $app
until_so 30 "the app to be ended behind the picker" gone
until_so 60 "$file in Android's file picker" tap_file "$file"
until_so 90 "the welcome, after the app was ended behind the picker" ask_welcome
private=yes
right=$(IFS=' '; echo "${words[*]}")
last=${words[9]}
other=zoom; [ "$last" != zoom ] || other=abacus
wrong="${right% *} $other"
pick_file "$file"
type_in 1 "${wrong// /%s}"
until_so 30 "the words in the field" typed_is "$wrong"
bring_back
adb shell input tap "$x" "$y"
until_so 90 "the wrong word to be refused" mentions "\"Those words don.{1,6}t open this backup\."
until_so 30 "the refused words to be in the field still" typed_is "$wrong"
until_so 30 "the field for the words" tap 'class="android.widget.EditText"'
sleep 1
# To the end, and only the last word anew
# shellcheck disable=SC2046
adb shell input keyevent $(printf 'KEYCODE_DPAD_DOWN %.0s' 1 2 3 4 5 6) KEYCODE_MOVE_END $(printf 'KEYCODE_DEL %.0s' $(seq ${#other}))
adb shell input text "$last" 2>/dev/null || fail "couldn't type the last word"
until_so 30 "the mended words in the field" typed_is "$right"
bring_back
opened=$(readies)
from=$(adb shell "date +%s.%N; input tap $x $y" | tr -d '\r')
at_home "brought back"
private=
until_so 30 "\"sanguity: ready\"" more_readies_than "$opened"
ready=$(grep 'flutter *: sanguity: ready' "$log" | tail -1 | awk '{print $1}')
awk -v a="$from" -v b="$ready" 'BEGIN {printf "Brought back in %.1f s\n", b - a}' | tee -a "$summary"
until_so 30 "the day of the backup it came from, $today" mentions "\"Backup: saved on $day\""
stop
tap_icon
locked "the records that were brought back"
unlock
press '"Show my recovery phrase"'
private=yes
type_pin
first=("${words[@]}")
until_so 30 "the recovery phrase" read_words
[ "${first[*]}" = "${words[*]}" ] || { words+=("${first[@]}"); fail "the phrase isn't the one from before"; }
adb shell input keyevent KEYCODE_BACK
until_so 30 "the phrase to go" no_words
private=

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
    until_so 90 "the welcome" ask_welcome
    private=yes
    pick_file "$file"
    type_in 1 "${right// /%s}"
    until_so 30 "the words in the field" typed_is "$right"
    bring_back
    cut_when "$when"
    private=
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
until_so 30 "the day of the backup it came from, $today" mentions "\"Backup: saved on $day\""

step "Without a screen lock"
stop
adb shell locksettings clear --old $pin
tap_icon
at_home "without a PIN"
until_so 30 "the line about the phone without a screen lock" \
  mentions '"This phone has no screen lock, so anyone holding it can open these records\.'
picture no-screen-lock

step "The phone's log"
# phrase_in_log: says which of the words are there, by number, and whose lines have them, without the words. A single word
# can be anyone's ("window"). The app's own lines have none that wasn't there before the phrase was; the others no two of
# them in a row, nor one with its number
phrase_in_log() {
  local own n found=1
  own=$(own_lines)
  grep -q 'sanguity: ready' <<<"$own" || fail "the app's own lines weren't found in the log"
  for n in 0 1 2 3 4 5 6 7 8 9; do
    if grep -qiwF -- "${words[n]}" <<<"$own" && ! grep -qiwF -- "${words[n]}" <<<"$own_before"; then
      found=0; echo "word $((n + 1)), in the app's lines"
    fi
    if in_log "\b$((n + 1))\. ?${words[n]}\b"; then found=0; echo "word $((n + 1)), with its number"; fi
    if [ $n != 9 ] && in_log "\b${words[n]}([^a-z]{1,4}|%s)${words[n + 1]}\b"; then
      found=0; echo "words $((n + 1)) and $((n + 2))"
    fi
  done
  return $found
}
# in_log <pattern>: whether any line of the log has it, and up to three of them
in_log() {
  local lines
  lines=$(grep -iE -m 3 -- "$1" "$log") || return 1
  without_words <<<"$lines" | cut -c1-400
  return 0   # it's there, whatever became of saying so
}
if phrase_in_log; then
  rm "$log"   # out/ goes to GitHub, whatever became of this
  fail "the phone's log has words of the recovery phrase, so it was deleted"
fi
if grep -E 'REQUEST_PERMISSIONS|GrantPermissionsActivity' "$log" | grep START; then fail "Android asked whether to allow something"; fi
no_crash
! grep -qiwF "$name" "$log" || fail "the log has the name"
echo OK
