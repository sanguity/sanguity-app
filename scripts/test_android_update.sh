#!/usr/bin/env bash
# On the simulated Android phone adb is connected to, in flight mode: from one version of the release app to the next. The last
# one people had gets records, a document, a schedule with reminders, a password and a backup, by taps; the new one goes over it, and all of
# that has to be there. Then the older over the newer, which Android refuses; a month in which nobody opens the app; and the
# newer one's backup in the older app, and the older one's in the newer. Not for a phone of your own: any copy of the app on it goes first, with its records and
# all of Downloads, and its PIN, its clock, its time zone and a few settings are changed. It needs an emulator without Google
# Play, whose shell can be root.
# Usage: bash scripts/test_android_update.sh <the last version's apk> <the new one's>
#   (the first from scripts/build_last.sh; after scripts/samples.py; $ANDROID_HOME with a platform and build tools, and Java)
# Leaves the phone's log and pictures in out/, but the password in none of them.
set -euo pipefail
last=${1:?Usage: $0 <the last version\'s apk> <the new one\'s>} new=${2:?Usage: $0 <the last version\'s apk> <the new one\'s>}
last=$(realpath "$last") new=$(realpath "$new")
cd "$(dirname "$0")/.."
# shellcheck source=scripts/android.sh
source scripts/android.sh
name=Ben med="Fictionamide 10 mg" dose="Fictionamide 10 mg, 1 tablet at 8:00"   # made up: medications_backup.dart
password=snorvik47quelbast83dromple   # words that no line of Android's own has
secret=$(sed -E 's/[0-9]+/|/g' <<<"$password")
kept=/data/data/$app/files/sanguity key=/data/data/$app/no_backup/data-key
zone=America/Phoenix   # where no clock is ever changed: a month on it's the same hour
sample=build/samples/MyChart.zip
[ -f "$sample" ] || fail "the file to add isn't there: run scripts/samples.py first"
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT   # the key goes with it
tools=$(find "$ANDROID_HOME/build-tools" -mindepth 1 -maxdepth 1 | sort -V | tail -1)

# ---------------------------------------------------------------- the two versions

# Android lets a version go over another only if one key signed both. Each build has the debug key of the machine that made it,
# so both get one that's made for this run
keytool -genkeypair -keystore "$work/key" -storepass android -keypass android -alias update -keyalg RSA -keysize 2048 -validity 10000 \
  -dname CN=update 2>/dev/null
code_of() { "$tools/aapt2" dump badging "$1" | sed -nE "s/^package: .* versionCode='([0-9]+)'.*/\1/p"; }
for one in last new; do
  "$tools/apksigner" sign --ks "$work/key" --ks-pass pass:android --out "$work/$one.apk" "${!one}"
done
last_code=$(code_of "$work/last.apk") new_code=$(code_of "$work/new.apk")
echo "Version codes: $last_code, then $new_code"
[ "$new_code" -gt "$last_code" ] || {
  echo "FAIL: phones take an update only if its version code is higher: raise the number after + in pubspec.yaml" >&2; exit 1; }
code() { local all; all=$(adb shell dumpsys package $app) && sed -nE 's/^ *versionCode=([0-9]+) .*/\1/p' <<<"$all" | sort -u; }

# ---------------------------------------------------------------- what's on the screen

# The version before this one had five tabs at the foot, with other names for some, and the rest under More. Once the last version
# has the two places too, what's here for older ones can go: old_tab, more_tab, more_list and has_old_ways with where they're used
old_tab() { case $1 in Today) echo Overview ;; Medicines) echo Meds ;; *) echo "$1" ;; esac; }
more_tab='"More(&#10;[^"]*)?"'   # which also says where it is among the others
# has_old_ways: on the screen as it was at the last look, once it's one that tells
has_old_ways() { place "$more_tab" && ! place "$initial"; }
tells_ways() { look; place "$initial" || place "$more_tab" || grep -qF '"Make a backup"' "$screen"; }
place_shows() {   # (instead of the one in android.sh)
  if has_old_ways; then grep -qE "(text|content-desc)=\"$(old_tab "$1")\\b[^>]* selected=\"true\"" "$screen"; return; fi
  local tab=Records; [ "$1" != Today ] || tab=Today
  grep -qE "(text|content-desc)=\"$tab\"[^>]* selected=\"true\"" "$screen" || return 1
  [ "$1" = Today ] || { grep -qF "\"$1\"" "$screen" && ! grep -qF '"Search records"' "$screen"; }
}
to_backups() {   # (and so is this)
  until_so 60 "the ways through the app" tells_ways
  if has_old_ways; then press "$more_tab"; else press "$initial"; fi
  press '"Backups"'
  on_backups
}

# open_app: from the icon to the records, behind the lock, which shows nothing of them before the PIN
open_app() {
  tap_icon
  until_so 90 "Android to ask for the PIN" asks_pin
  until_so 30 "the lock without Android's prompt" cancel
  lacks "$screen" -E "\b$name\b|Fictionamide|Ferritin|Knee" || fail "locked, and yet a screen reader gets the records"
  press '"Unlock"'
  type_pin
  whose $name Today
}
# to_place <Today or a page of Records>
to_place() {
  until_so 60 "$1" nearer_to "$1"
  whose $name "$1"
}
nearer_to() {
  local old; old=$(old_tab "$1")
  ! at_place "$1" || return 0
  if has_old_ways; then place "\"$old&#10;[^\"]*\"" || place "\"$old\"" || return 1
  elif place "$initial"; then
    if [ "$1" = Today ]; then place "$(foot Today)" || return 1
    elif grep -qF '"Search records"' "$screen"; then place "\"$1(&#10;[^\"]*)?\"" || return 1   # with what stands under its name
    else place "$(foot Records)" || return 1; fi
  elif grep -qF '"Make a backup"' "$screen"; then back; return 1   # that page has nothing at the foot
  else return 1; fi
  adb shell input tap "$x" "$y"
  sleep 1
  return 1
}
# further_down <what> <pattern>: until it's on the screen, further down the page too
further_down() { until_so 60 "$1" seen_now "$2"; }
seen_now() {
  mentions "$1" && return
  adb shell input swipe 500 1500 500 900 300
  return 1
}
back() { adb shell input keyevent KEYCODE_BACK; sleep 1; }
reminds='"Remind me(&#10;[^"]*)?"[^>]* checked="true"'
# The document is a file of its own, beside the database: its words are there only if that can still be opened
the_document() {
  local old=
  until_so 60 "the ways through the app" tells_ways
  if has_old_ways; then
    old=yes
    until_so 60 "the list under More" more_list
    press '"Documents"'
  else to_place Papers; fi
  press '"Knee_Letter&#10;[^"]*Opens its page"'
  until_so 60 "the document's own words" mentions 'quorvelin blenthrop'
  back
  until_so 30 "the documents" mentions '"Knee_Letter&#10;'
  [ -z "$old" ] || { back; until_so 30 "the list under More" more_list; }
}
more_list() {
  mentions '"Documents"' '"Backups"' && return
  # (one of its pages may be open there, about backups say)
  if has_part "(text|content-desc)=\"More\\b[^>]* selected=\"true\""; then back; else tap "$more_tab" && sleep 1; fi
  return 1
}
the_lab() {
  to_place Labs
  further_down "the lab result" '"Ferritin&#10;41 ng/mL'
}
# the_dose <"Undo" or "Mark taken">: today's dose is on Medicines, with that to do. The last version has the day's doses on the
# page itself; where they're under a line that opens them, that's tapped for as long as they aren't open
the_dose() {
  local line_was=
  until_so 60 "today's dose, with \"$1\"" dose_there "$1"
}
# A screen reader isn't told in what's read here whether the line is open. But an open one has the dose right under it. So it's
# closed where there'd be room for that on the screen, or where the page doesn't go further down; else what's below comes up first
dose_there() {
  mentions "\"$1: $dose" && return
  place "\"Today.{1,6}s doses(&#10;[^\"]*)?\"" || return 1
  if [ "$y" -lt 1000 ] || [ "$y" = "$line_was" ]; then
    line_was=
    adb shell input tap "$x" "$y"
  else
    line_was=$y
    adb shell input swipe 500 1500 500 900 300
  fi
  sleep 1
  return 1
}
# all_of_it: the document, the lab, today's dose and the schedule's line, as this version shows them
all_of_it() {
  the_document
  the_lab
  to_place Medicines
  the_dose Undo
  further_down "the medication, with its schedule" "\"$med&#10;[^\"]*1 tablet at 8:00[^\"]* every day"
  press "\"${med}[^\"]*Opens its page\""
  further_down "the schedule's line" '"1 tablet at 8:00[^"]* every day, from '
  further_down "\"Remind me\", turned on" "$reminds"
  back
  whose $name Medicines
}

# ---------------------------------------------------------------- what's kept

# counts: how many rows each table of the records has, but for the app's own notes: what was opened, asked and read. What's in
# the rows only the screens show (all_of_it): a setting that's lost its value would go unseen
counts() {
  local end
  for end in "" -wal; do
    rm -f "$work/db$end"
    ! there "$kept/data/sanguity.db$end" || adb exec-out su 0 cat "$kept/data/sanguity.db$end" > "$work/db$end"
  done
  python3 -I - "$work/db" <<'PY'
import sqlite3, sys
NOTES = {"meta", "activity", "jobs", "uploads", "upload_files", "sessions", "latest_seen", "news_seen", "document_text"}
db = sqlite3.connect(sys.argv[1])
for name, in db.execute("SELECT name FROM sqlite_master WHERE type='table' ORDER BY name").fetchall():
    if name not in NOTES and not name.startswith("sqlite_") and (n := db.execute(f'SELECT count(*) FROM "{name}"').fetchone()[0]):
        print(name, n)
PY
  rm -f "$work"/db*
}
# files: what was added and the documents, sealed as they are, each with its checksum. Only ever counted in what's printed
files() { adb shell "su 0 sh -c 'cd $kept/data/profiles && find . -type f -exec sha256sum {} +'" | tr -d '\r' | sort -k 2; }
# same_counts <what happened>: the app is closed, and has as many of everything as $before, and the very files of $files_before
same_counts() {
  local now; now=$(counts)
  [ "$(files)" = "$files_before" ] || fail "the files of the records aren't the same $1"
  [ "$now" = "$before" ] || fail "the records have other counts $1: $(diff <(echo "$before") <(echo "$now") | grep '^[<>]' | xargs)"
  echo "The same counts of records, and the same $(wc -l <<<"$files_before") files, $1"
}
# The reminders still ahead, each with its moment
those_set() {
  local time; time=$(adb shell date +%s | tr -d '\r')
  adb shell "su 0 cat /data/data/$app/no_backup/reminders.json" | python3 -I -c 'import json, sys
now = int(sys.argv[1]) * 1000
print("\n".join(sorted(f"{it["at"]} {it["id"]}" for it in json.load(sys.stdin)["all"] if it["at"] > now)))' "$time"
}
save_backup() {   # from the page about backups. $file: its name
  file=Sanguity-backup-$day.sanguity
  to_sheet
  press "$save_button"
  until_so 90 "\"Saved on\"" mentions '"Backup: saved on ' '"Saved on '
  [ "$(adb shell "tail -c 8 /sdcard/Download/$file")" = SGPHONE2 ] || fail "$file isn't a whole backup"
}

# ================================================================

# A made-up hospital's export, with a letter as its document that both versions can show
cp "$sample" "$work/export.zip"
python3 -I -c 'import sys, zipfile
with zipfile.ZipFile(sys.argv[1], "a") as z:
    z.writestr("documents/2026-02-14_Knee_Letter.txt", "Dear Ben,\nyour made-up knee has healed: quorvelin blenthrop.\n")' "$work/export.zip"
bash scripts/build_sender.sh "$work/sender.apk" "$work/export.zip"
sed -nE "s/^ +'([A-Za-z0-9+\/=]+)';?$/\1/p" integration_test/medications_backup.dart | base64 -d > "$work/ben.sanguity"
begin
trap 'rm -rf "$work"; ended' EXIT
[ "$(adb shell su 0 id -u | tr -d '\r')" = 0 ] || fail "this phone's shell can't be root"
adb shell svc power stayon true
adb shell settings put system screen_off_timeout 1800000
adb shell settings put global auto_time 0
adb shell "rm -rf /sdcard/Download/*"
adb push "$work/ben.sanguity" /sdcard/Download/ben.sanguity >/dev/null
adb push testdata/newer.sanguity /sdcard/Download/newer.sanguity >/dev/null
until_so 120 "a PIN, without Android's own lock screen" has_pin
in_zone $zone
day=$(date -d "$(adb shell date +%Y-%m-%d | tr -d '\r') + 1 day" +%Y-%m-%d)
clock_is 08:30
adb install "$work/sender.apk"
limit=300 adb install "$work/last.apk"
[ "$(code)" = "$last_code" ] || fail "the phone says the version code is $(code)"
adb shell pm grant $app android.permission.POST_NOTIFICATIONS

step "Records in the last version: a medication, from a backup"
tap_icon
until_so 90 "the welcome" ask_welcome
to_picker
until_so 120 "ben.sanguity to be picked" tap_file ben.sanguity
whose $name Today

step "A schedule, with reminders"
to_place Medicines
press "\"${med}[^\"]*Opens its page\""
press '"Add a schedule"'
until_so 60 "the form" mentions '"Time 1' 'EditText'
type_in 1 1
hide_keyboard
type_in 2 tablet
hide_keyboard
remind_on() { mentions "$reminds" || { press_now '"Remind me' && sleep 1; return 1; }; }
until_so 60 "\"Remind me\" to be on" remind_on
press '"Save"'
until_so 60 "\"Schedule saved.\"" mentions 'Schedule saved\.'
back
until_so 60 "two alarms for each reminder" all_set

# add <what the sender sends> <what the review says> <its button> <what's said after>
# (a version of the app that adds an export by itself goes straight to the last with it; the one before has the check for all)
checks() { mentions 'Check before adding' "$1"; }
checks_or_added() { checks "$1" || mentions "$2"; }
add() {
  adb shell am start -f 0x18000000 -n com.sanguity.sender/.Sender --es how "$1"
  until_so 60 "the question whose records these are" mentions "Add to $name.{1,6}s records" 'Sent by another app:'
  sleep 2   # a tap just as it comes is taken for one that was meant for what was there before
  press '"Add"'
  until_so 180 "what's in the file" checks_or_added "$2" "$4"
  if checks "$2"; then
    sleep 2
    press "$3"
  fi
  until_so 120 "that it was added" mentions "$4"
  sleep 2   # as above
  press '"Done"'
}
step "A lab result and a document, from another app's files"
add labs Ferritin '"Add 1 record"' '1 record added'
add carried '[0-9]+ new records' '"Add [0-9]+ records"' '[0-9]+ records added'

step "A password, a backup, and a dose after it"
to_backups
private=yes
press 'content-desc="Add a password'
# This is the last version people had: one from before the phone's lock was asked here goes straight to the fields
pin_or_fields() { asks_pin || mentions 'EditText'; }
until_so 60 "Android to ask for the PIN, or the fields for the password" pin_or_fields
if asks_pin; then type_pin; fi
type_in 1 "$password"
hide_keyboard
type_in 2 "$password"
hide_keyboard
press '"Save"'
until_so 90 "the page to say that new backups open only with the password" says "Backups" "$only_with"
private=
save_backup
first_file=$file
saved_on="Backup: saved on $(LC_ALL=C date -d "$day" '+%b %-d, %Y')"   # as the new version writes a day: the last one may write it otherwise
to_place Medicines
the_dose "Mark taken"
press "\"Mark taken: $dose"
until_so 60 "the dose to be taken" mentions "\"Undo: $dose"
all_of_it
picture last-version
until_so 60 "two alarms for each reminder" all_set
close_app
before=$(counts) files_before=$(files) reminders_before=$(those_set)
echo "Its records, by table:"; echo "$before"
for table in results med_reminders med_doses profiles documents; do grep -qE "^$table [1-9]" <<<"$before" || fail "the records have no $table, so counting them shows nothing"; done
[ -n "$files_before" ] || fail "the records have no files, so comparing them shows nothing"

step "The new version over it, not opened yet"
ready_before=$(readies)
limit=300 adb install -r "$work/new.apk"
[ "$(code)" = "$new_code" ] || fail "the phone says the version code is $(code)"
until_so 120 "the reminders to be set again" all_set
[ "$(those_set)" = "$reminders_before" ] || fail "other reminders are set than before the update"
[ "$(readies)" = "$ready_before" ] || fail "the records were opened for it"

step "Opened: the lock asks, and all is there"
open_app
picture updated
all_of_it
picture updated-meds
to_backups
until_so 30 "\"$saved_on\", the day of before the update" says "$saved_on" "$only_with"
until_so 30 "the switch to be on" mentions 'content-desc="Add a password"[^>]* checked="true"'
private=yes
press '"Show my password"'
type_pin
until_so 30 "the password of before the update" says "$password"
back
on_backups
lacks "$screen" -iE "$secret" || fail "the password is still there after leaving its page"
private=
until_so 60 "the reminders to be set again" all_set
[ "$(those_set)" = "$reminders_before" ] || fail "other reminders are set once the new version was opened"
close_app
same_counts "after the update"
echo "- An update from $last_code to $new_code keeps: $(xargs <<<"$before") (records by table), $(wc -l <<<"$files_before") files, a document's words, the lab, today's dose, the schedule's line with \"Remind me\", $(wc -l <<<"$reminders_before") reminders (also before it's opened), the backups' password and day, and the lock asks" | tee -a "$summary"

step "The older version over the newer"
said=$(limit=300 adb install --no-incremental -r "$work/last.apk" 2>&1) && fail "Android put the older version over the newer"
echo "$said"
grep -q INSTALL_FAILED_VERSION_DOWNGRADE <<<"$said" || fail "Android refused it for another reason"
[ "$(code)" = "$new_code" ] || fail "the phone says the version code is $(code)"
open_app
all_of_it
close_app
same_counts "after the older version was refused"
echo "- The older version over the newer: Android refuses it (INSTALL_FAILED_VERSION_DOWNGRADE), and the records are still there" | tee -a "$summary"

step "Nobody opens it for a month"
show 0 || fail "$(shown) reminders show already"
ready_before=$(readies)
day=$(date -d "$day + 30 days" +%Y-%m-%d)
clock_is 10:05
until_so 180 "the reminders of today's dose and of a backup, and no older ones" show 2
echo "Still set: $(ahead)"
[ "$(readies)" = "$ready_before" ] || fail "the records were opened for them"
adb shell cmd statusbar expand-notifications
sleep 2
picture after-a-month
# Android may show the two as one, and a tap on that only opens the app: it's unfolded first, by the button beside its name. A line of
# such a one is the phone's own (com.android.systemui:id/), a reminder's has Android's name for it (android:id/). Nothing is tapped
# until two looks are the same: Android moves them about for some seconds
backup_said='"Sanguity: it.{1,6}s time to save a backup'
list_was=
backup_tapped() {
  local list at
  ! asks_pin || return 0
  list=$(grep -E '"Sanguity: |id/expand_button"' "$screen" | grep -oE '(text|resource-id|bounds)="[^"]*"')
  if ! place "$backup_said" || [ "$list" != "$list_was" ]; then list_was=$list; return 1; fi
  list_was=
  if grep -E "$backup_said" "$screen" | head -1 | grep -q 'resource-id="android:id/'; then
    echo "Tapped: the reminder"
  else
    echo "Tapped: the button that unfolds the two"
    at=$y
    place 'id/expand_button"' || { x=945 y=$((at - 78)); }
  fi
  cp "$screen" out/before-the-tap.xml
  adb shell input tap "$x" "$y"
  sleep 2
  return 1
}
until_so 120 "a tap on the reminder to save a backup to open the app, locked" backup_tapped
type_pin
on_backups
until_so 30 "the page to ask for a backup" says "There are new records since your last backup."
until_so 90 "the reminders to be set again, up to their full number" all_set
echo "Set again: $(ahead)"
picture asks-for-a-backup
save_backup
until_so 60 "the backup's reminder to be gone, and the dose's to stay" show 1
all_of_a_month() {
  the_document
  the_lab
  to_place Medicines
  the_dose "Mark taken"
  further_down "the medication, with its schedule" "\"$med&#10;[^\"]*1 tablet at 8:00[^\"]* every day"
}
all_of_a_month
close_app
same_counts "after a month"
echo "- After a month away: a reminder of the backup and of the day's dose, the page asks for a backup, and $(ahead) reminders are set again" | tee -a "$summary"

step "Backups in the older version, just installed"
adb uninstall $app
limit=300 adb install "$work/last.apk"
tap_icon
until_so 90 "the welcome" ask_welcome
to_picker
until_so 120 "newer.sanguity to be picked" tap_file newer.sanguity
until_so 90 "it to be refused, as a later version's" says "This backup was made by a newer version of Sanguity. Update the app, then try again."
picture newer-refused
# The app's copy of the file goes once that page is left
back
nothing_left() {
  local left
  ask_welcome || return 1
  there "$kept/tmp" || return 1   # else a phone that doesn't answer would say that nothing is there
  for left in "$kept/data.restoring" "$kept/data/sanguity.db" "$kept/tmp/incoming.sanguity" "$key"; do ! there "$left" || return 1; done
}
until_so 30 "the welcome again, and nothing left of the refused backup" nothing_left
# The new version writes the records as the last one does, so its own backup opens there. Once it doesn't, it has to be refused
# as the one above
to_picker
# open_backup <file>: once Android's picker is there
open_backup() {
  until_so 120 "$1 to be picked" tap_file "$1"
  until_so 60 "the app to ask for the password" says "This backup has a password" "Open the backup"
  private=yes
  type_in 1 "$password"
  hide_keyboard
  press '"Open the backup"'
  whose $name Today
  private=
}
open_backup "$file"
all_of_a_month
close_app
same_counts "in the older version, from the newer one's backup"
echo "- The older version refuses a backup of a later one's and keeps nothing of it; the newer one's, whose records are written the same way, it opens" | tee -a "$summary"

step "The older version's backup in the new one, just installed"
adb uninstall $app
limit=300 adb install "$work/new.apk"
tap_icon
until_so 90 "the welcome" ask_welcome
to_picker
open_backup "$first_file"
all_of_a_month
close_app
before=$(grep -v '^med_doses ' <<<"$before")   # the dose was logged after that backup
same_counts "in the new version, from the older one's backup"
echo "- The new version, just installed, opens the older one's own backup with its password: the document, the lab and the schedule are there" | tee -a "$summary"

step "The phone's log"
if ! lacks "$log" -iE "$secret"; then
  LC_ALL=C grep -aiE -m 3 "$secret" "$log" | without_secret | cut -c1-400 || true
  fail "the phone's log has the backup's password"   # ended deletes it
fi
no_crash
adb uninstall com.sanguity.sender >/dev/null
echo OK
