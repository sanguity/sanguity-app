#!/usr/bin/env bash
# On the simulated Android phone adb is connected to, in flight mode: from one version of the release app to the next. The last
# one people had gets records, a schedule with reminders, a password and a backup, by taps; the new one goes over it, and all of
# that has to be there. Then the older over the newer, which Android refuses; a month in which nobody opens the app; and the
# newer one's backup in the older app. Not for a phone of your own: any copy of the app on it goes first, with its records and
# all of Downloads, and its PIN, its clock, its time zone and a few settings are changed. It needs an emulator without Google
# Play, whose shell can be root.
# Usage: bash scripts/test_android_update.sh <the last version's apk> <the new one's>
#   (the first from scripts/build_last.sh; $ANDROID_HOME with a platform and build tools, and Java)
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
work=$(mktemp -d)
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

# open_app: from the icon to the records, behind the lock, which shows nothing of them before the PIN
open_app() {
  tap_icon
  until_so 90 "Android to ask for the PIN" asks_pin
  until_so 30 "the lock without Android's prompt" cancel
  lacks "$screen" -E "\b$name\b|Fictionamide|Ferritin" || fail "locked, and yet a screen reader gets the records"
  press '"Unlock"'
  type_pin
  whose $name Overview
}
to_tab() {
  until_so 60 "the tab $1" on_tab "$1"
  whose $name "$1"
}
on_tab() {
  has_part "(text|content-desc)=\"$1\\b[^>]* selected=\"true\"" && return
  place "\"$1&#10;[^\"]*\"" || place "\"$1\"" || return 1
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
# all_of_it: the lab, today's dose and the schedule's line, as this version shows them
all_of_it() {
  to_tab Labs
  until_so 60 "the lab result" mentions '"Ferritin&#10;41 ng/mL'
  to_tab Meds
  until_so 60 "today's dose, taken" mentions "\"Undo: $dose"
  further_down "the medication, with its schedule" "\"$med&#10;[^\"]*1 tablet at 8:00[^\"]* every day"
  press "\"${med}[^\"]*Opens its page\""
  further_down "the schedule's line" '"1 tablet at 8:00[^"]* every day, from '
  further_down "\"Remind me\", turned on" "$reminds"
  back
  whose $name Meds
}

# ---------------------------------------------------------------- what's kept

# counts: how many rows each table of the records has, but for the app's own notes: what was opened, asked and read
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
# same_counts <what happened>: the app is closed, and has as many of everything as $before
same_counts() {
  local now; now=$(counts)
  [ "$now" = "$before" ] || fail "the records have other counts $1: $(diff <(echo "$before") <(echo "$now") | grep '^[<>]' | xargs)"
  echo "The same counts of records $1"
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

bash scripts/build_sender.sh "$work/sender.apk"
sed -nE "s/^ +'([A-Za-z0-9+\/=]+)';?$/\1/p" integration_test/medications_backup.dart | base64 -d > "$work/ben.sanguity"
begin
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
whose $name Overview

step "A schedule, with reminders"
to_tab Meds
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

step "A lab result, from another app's file"
adb shell am start -f 0x18000000 -n com.sanguity.sender/.Sender --es how labs
until_so 60 "the question whose records these are" mentions "Add to $name.{1,6}s records" 'Sent by another app:'
sleep 2   # a tap just as it comes is taken for one that was meant for what was there before
press '"Add"'
until_so 180 "what's in the file" mentions 'Check before adding' 'Ferritin'
sleep 2
press '"Add 1 record"'
until_so 120 "that it was added" mentions '1 record added'
press '"Done"'

step "A password, a backup, and a dose after it"
to_backups
private=yes
press 'content-desc="Add a password'
type_in 1 "$password"
hide_keyboard
type_in 2 "$password"
hide_keyboard
press '"Save"'
until_so 90 "the page to say that new backups open only with the password" says "Backups" "$only_with"
private=
save_backup
saved_on=$(sed -nE 's/.*"(Backup: saved on [^"]*)".*/\1/p' "$screen" | head -1)
to_tab Meds
press "\"Mark taken: $dose"
until_so 60 "the dose to be taken" mentions "\"Undo: $dose"
all_of_it
picture last-version
until_so 60 "two alarms for each reminder" all_set
close_app
before=$(counts) reminders_before=$(those_set)
echo "Its records, by table:"; echo "$before"
for table in results med_reminders profiles; do grep -qx "$table 1" <<<"$before" || fail "the records have no $table, so counting them shows nothing"; done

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
until_so 30 "\"$saved_on\", as before" says "$saved_on" "$only_with"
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
echo "- An update from $last_code to $new_code keeps: $(xargs <<<"$before") (records by table), the lab, today's dose, the schedule's line with \"Remind me\", $(wc -l <<<"$reminders_before") reminders (also before it's opened), the backups' password and day, and the lock asks" | tee -a "$summary"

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
# (where Android shows the two as one, the first tap only opens that)
backup_tapped() { asks_pin || { tap '"Sanguity: it.{1,6}s time to save a backup' && sleep 2; return 1; }; }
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
  to_tab Labs
  until_so 60 "the lab result" mentions '"Ferritin&#10;41 ng/mL'
  to_tab Meds
  until_so 60 "today's dose, not taken" mentions "\"Mark taken: $dose"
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
  for left in "$kept/data.restoring" "$kept/data/sanguity.db" "$kept/tmp/incoming.sanguity" "$key"; do ! there "$left" || return 1; done
}
until_so 30 "the welcome again, and nothing left of the refused backup" nothing_left
# The new version writes the records as the last one does, so its own backup opens there. Once it doesn't, it has to be refused
# as the one above
to_picker
until_so 120 "$file to be picked" tap_file "$file"
until_so 60 "the app to ask for the password" says "This backup has a password" "Open the backup"
private=yes
type_in 1 "$password"
hide_keyboard
press '"Open the backup"'
whose $name Overview
private=
all_of_a_month
close_app
same_counts "in the older version, from the newer one's backup"
echo "- The older version refuses a backup of a later one's and keeps nothing of it; the newer one's, whose records are written the same way, it opens" | tee -a "$summary"

step "The phone's log"
if ! lacks "$log" -iE "$secret"; then
  LC_ALL=C grep -aiE -m 3 "$secret" "$log" | without_secret | cut -c1-400 || true
  fail "the phone's log has the backup's password"   # ended deletes it
fi
no_crash
adb uninstall com.sanguity.sender >/dev/null
rm -rf "$work"
echo OK
