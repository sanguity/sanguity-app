#!/usr/bin/env bash
# On the simulated Android phone adb is connected to, in flight mode: brings back a backup with three reminders a day in the
# release app, closes the app, and sees that they come: by themselves, on a locked phone without a name, after a restart and
# after an update. A tap on one opens whose it is, behind the lock. From outside, by what the screen and Android say. Not for a
# phone of your own: any copy of the app on it goes first, with its records and all of Downloads, and its PIN, its clock, its
# time zone and a few settings are changed. It needs an emulator without Google Play, whose shell can be root.
# Usage: bash scripts/test_android_reminders.sh <release apk>
# Leaves the phone's log and pictures in out/.
set -euo pipefail
apk=${1:?Usage: $0 <release apk>}
cd "$(dirname "$0")/.."
# shellcheck source=scripts/android.sh
source scripts/android.sh
file=reminders.sanguity
zone=America/New_York

how_late() {
  local late; late=$(($(adb shell date +%s | tr -d '\r') - $(TZ=$zone date -d "$day $1" +%s)))
  [ $late -ge 0 ] || fail "it came before $1"
  echo "The reminder of $1 came within $late s of it" | tee -a "$summary"
}

begin
[ "$(adb shell su 0 id -u | tr -d '\r')" = 0 ] || fail "this phone's shell can't be root"
adb shell svc power stayon true
adb shell settings put system screen_off_timeout 1800000
adb shell settings put global auto_time 0
adb shell "rm -rf /sdcard/Download/*"
from=$(mktemp)
sed -nE "s/^ +'([A-Za-z0-9+\/=]+)';?$/\1/p" integration_test/reminders_backup.dart | base64 -d > "$from"
adb push "$from" /sdcard/Download/$file >/dev/null
rm "$from"
until_so 120 "a PIN, without Android's own lock screen" has_pin
in_zone $zone
day=$(date -d "$(adb shell date +%Y-%m-%d | tr -d '\r') + 1 day" +%Y-%m-%d)
clock_is 07:57:30
limit=300 adb install "$apk"

# Android tells the app of these as of one that was swiped away. (A swipe itself is no use here: this phone let one go back
# to its place time after time, however far it went)
cleared() { show 0 || { tap '"Clear all"' && sleep 2 && show 0; }; }
# It hears of it in Android's own time
none_kept() { [ "$(brought)" = 0 ] && all_set; }
# The notice that the phone is in another time zone
told() { [ "$(adb shell dumpsys notification --noredact | grep -cE "NotificationRecord\(0x[0-9a-f]+: pkg=$app .*id=2 tag=null")" != 0 ]; }
not_told() { ! told; }

step "A backup with reminders"
tap_icon
until_so 90 "the welcome" ask_welcome
to_picker
until_so 120 "$file to be picked" tap_file "$file"
whose Ada Overview   # the first of them
until_so 60 "two alarms for each reminder" all_set
echo "Reminders set: $(ahead)"
adb shell pm grant $app android.permission.POST_NOTIFICATIONS
close_app
show 0 || fail "a reminder shows before its time"
ready_before=$(readies)

step "The one of 8:00, with the app closed"
until_so 900 "the reminder of 8:00" show 1
how_late 08:00
[ "$(readies)" = "$ready_before" ] || fail "the records were opened for it"

step "On the locked phone"
adb shell settings put secure lock_screen_show_notifications 1
adb shell settings put secure lock_screen_allow_private_notifications 0
adb shell input keyevent KEYCODE_SLEEP
sleep 8
adb shell input keyevent KEYCODE_WAKEUP
without_name() { look; grep -qE '"Sanguity: a dose is due"' "$screen"; }
until_so 30 "the reminder on the locked phone" without_name
picture locked-phone
lacks "$screen" -w Ben || fail "the locked phone shows the name"
phone_opened() {
  adb shell wm dismiss-keyguard
  sleep 2
  no_lock_screen && return
  adb shell input text $pin
  adb shell input keyevent KEYCODE_ENTER
  sleep 2
  no_lock_screen
}
until_so 60 "the phone to be unlocked" phone_opened

step "A tap on it"
adb shell cmd statusbar expand-notifications
until_so 60 "the reminder, with the name" tap '"Sanguity: a dose is due for Ben"'
until_so 90 "Android to ask for the PIN" asks_pin
until_so 30 "the lock without Android's prompt" cancel
lacks "$screen" -wE "Ada|Ben|Medications|Meds" || fail "locked, and yet a screen reader gets whose it is"
press '"Unlock"'
type_pin
whose Ben Meds
picture tapped
until_so 30 "it to be gone" show 0

step "A tap while Android's save sheet is open"
to_overview() { press '(text|content-desc)="Overview\b'; whose Ben Overview; }
screens() { adb shell dumpsys activity activities | grep -oE "ActivityRecord\{[0-9a-f]+ u0 $app/[^ ]+" | sort -u | wc -l; }
to_overview
to_backups
to_sheet
ready_before=$(readies)
clock_is 10:00:05
until_so 120 "the reminder of 10:00" show 1
adb shell cmd statusbar expand-notifications
until_so 60 "the reminder, over the sheet" tap '"Sanguity: a dose is due for Ben"'
in_again() { ! asks_pin || type_pin; has_part '(text|content-desc)="Ben\b'; }   # it may have been away for a minute
until_so 90 "the app, without the sheet" in_again
whose Ben Meds
[ "$(screens)" = 1 ] || fail "the app has $(screens) screens, one over the other"
[ "$(readies)" = "$ready_before" ] || fail "the app was opened a second time"
to_overview   # and the engine answers this screen still: it makes a backup
to_backups
to_sheet
adb shell input keyevent KEYCODE_BACK
on_backups

step "Another app can't choose what's opened"
close_app
adb shell am force-stop $app
until_so 30 "no alarms, as Android forgets them with a stop" none_set
adb shell am start -n $app/.MainActivity -a $app.OPEN.0123456789abcdef -d "sanguity:/x" >/dev/null
type_pin
whose Ben Overview   # as at any opening
until_so 60 "the reminders to be set again" all_set

# Nobody looks, but Android still has the app. It's past 10:00 here and past 15:00 in London, where 12:00 is over: that one was
# to come here, and never did. Those of 8:00 and 10:00 came here and were tapped
step "Another time zone, with the app behind"
adb shell input keyevent KEYCODE_HOME
until_so 30 "the app to go behind" behind
show 0 || fail "a reminder shows before the phone is in another time zone"
in_zone Europe/London
until_so 90 "the reminder that never came to show" show 1
until_so 60 "the reminders to be set by London's clock" all_set
sleep 10
show 1 || fail "$(shown) reminders show: one that was tapped came back"
in_zone $zone
until_so 90 "it to be gone, as it's still to come here" show 0
until_so 60 "the reminders to be set again" all_set
until_so 30 "no notice of another time zone, as the app has asked the engine" not_told
close_app

step "The clock put forward, and back"
clock_is 12:00:05
until_so 120 "the reminder of 12:00" show 1
clock_is 10:30
until_so 60 "it to be gone, as it's still to come" show 0
until_so 60 "the reminders to be set again" all_set

# From 10:30 in New York to 0:30 the day after in Tokyo. The one of 12:00 is over there: only the engine can say whether it's due
step "Another time zone, with the app closed"
ready_before=$(readies)
in_zone Asia/Tokyo
until_so 60 "the notice that it's another time zone" told
until_so 60 "the reminders to be set by Tokyo's clock" all_set
show 0 || fail "a reminder shows that nobody asked the engine about"
zone=Asia/Tokyo
day=$(date -d "$day + 1 day" +%Y-%m-%d)
clock_is 07:59:30
until_so 900 "the reminder of 8:00 in Tokyo" show 1
how_late 08:00
[ "$(readies)" = "$ready_before" ] || fail "the records were opened for it"
adb shell cmd statusbar expand-notifications
sleep 2
picture another-time-zone
until_so 60 "the notice" tap '"You.{1,6}re in another time zone\. Open Sanguity to check today.{1,6}s doses\."'
type_pin
whose Ada Overview
until_so 60 "the notice to be gone" not_told
until_so 60 "the reminders to be set by the engine" all_set
show 1 || fail "$(shown) reminders show in Tokyo, and one came"
close_app
# Back, it's 18:00 the day before. That dose's reminder came, so it doesn't at New York's 8:00; the one of 10:00 does
in_zone America/New_York
until_so 60 "the notice, again" told
zone=America/New_York
clock_is 08:00:05
sleep 20
show 1 || fail "$(shown) reminders show: the one of 8:00 came a second time, or is gone"
clock_is 10:00:05
until_so 120 "the reminder of 10:00" show 2
adb shell am start -n $app/.MainActivity >/dev/null
type_pin
whose Ada Overview
until_so 60 "the notice to be gone" not_told
until_so 60 "the reminders to be set by the engine" all_set
close_app
adb shell cmd statusbar expand-notifications
until_so 60 "the reminders to be cleared away" cleared
until_so 180 "the app to hear of it" none_kept

step "Restarted, and never opened"
adb shell locksettings clear --old $pin
kill "$logging" 2>/dev/null || true
start_of() { adb shell su 0 cat /proc/sys/kernel/random/boot_id 2>/dev/null | tr -d '\r'; }
first=$(start_of)
[ -n "$first" ] || fail "Android doesn't say which start this is"
adb reboot
# Not the one before, which still answers for a moment
started() {
  local now; now=$(start_of) && [ -n "$now" ] && [ "$now" != "$first" ] \
    && [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ]
}
until_so 300 "the phone to start" started
follow_log
until_so 120 "the phone to be done starting" settled
until_so 120 "the reminders to be set again" all_set
show 0 || fail "a reminder shows before its time"
ready_before=$(readies)
day=$(date -d "$day + 1 day" +%Y-%m-%d)
clock_is 09:59
until_so 120 "the reminder of 8:00, which is late now" show 1
until_so 900 "the reminder of 10:00" show 2
how_late 10:00

step "Updated, and never opened"
before=$(records)
limit=300 adb install -r "$apk"
# Android takes them away with the old version
back_again() { local now; now=$(records); [ "$(wc -l <<<"$now")" = 2 ] && ! grep -qxF "$before" <<<"$now"; }
until_so 120 "both that were there to be shown again" back_again
until_so 120 "the reminders to be set again" all_set
clock_is 12:00:05
until_so 120 "the reminder of 12:00" show 3
[ "$(readies)" = "$ready_before" ] || fail "the records were opened for them"
adb shell cmd statusbar expand-notifications
sleep 2
picture in-the-shade
until_so 60 "the reminders to be cleared away" cleared
since=$SECONDS
until_so 180 "the app to hear of it, or the ones that were cleared away would come back" none_kept
echo "The app heard within $((SECONDS - since)) s that its reminders were cleared away"

step "The phone's log"
no_crash
lacks "$log" -iE "is due for|fictionamide" || fail "the log has a reminder's words"
echo OK
