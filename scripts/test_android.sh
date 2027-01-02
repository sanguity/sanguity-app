#!/usr/bin/env bash
# Runs the app on the simulated Android phone adb is connected to, in flight mode: first the tests in integration_test/,
# then the release app, opened in the ways a person opens it, in other time zones, and with a file from another app. Not for a
# phone of your own: any copy of the app on it goes first, with its records, and flight mode, the clock, the time zone and a few
# settings stay changed. It needs an emulator without Google Play, whose shell can be root.
# Usage: bash scripts/test_android.sh <release apk>     (the engine fetched, and packaged for Android)
# Leaves the phone's log and a picture of each opening in out/, and the figures in $GITHUB_STEP_SUMMARY.
set -euo pipefail
apk=${1:?Usage: $0 <release apk>}
cd "$(dirname "$0")/.."
# shellcheck source=scripts/android.sh
source scripts/android.sh
name=Ben              # adb can't type an accent
same_process() { [ "$(process)" = "$pid" ] || fail "the process was $pid and is now '$(process)' ($1)"; }

carried=$(mktemp -d)
begin

# shellcheck source=scripts/env.sh
source scripts/env.sh
# in_the_app <test> <flutter's options...>: one test in integration_test/, in a build of its own, on a phone without the app,
# or, where $again is set, with the app and its data as they are. What flutter says goes to out/, under the test's name
in_the_app() {
  local test=$1 said=$out/$1${again:+-again}.txt; shift
  echo "== integration_test/$test.dart $*"
  [ -n "${again:-}" ] || adb uninstall $app >/dev/null 2>&1 || true
  timeout 1500 flutter test "integration_test/$test.dart" --reporter expanded "$@" | tee "$said" | pictures_of \
    || fail "integration_test/$test.dart failed, or took over 25 minutes"
  grep -q 'All tests passed!' "$said" || fail "integration_test/$test.dart didn't run"
}
# allow <what>: Android's question about the camera or reminders, the only ones the app has it ask here (asked: android.sh fails
# at any other)
allow() {
  asked=yes until_so 60 "Android to ask about $1" tap "$allows"
  asked=yes until_so 60 "Android's question about $1 to go" answered
}
allows='id/permission_allow(_foreground_only)?_button"'
# answered: whether the question is gone. A tap while it comes in goes to what's behind it, so it's tapped again till it is
answered() {
  sleep 1
  look
  [ -s "$screen" ] || return 1
  place "$allows" || return 0
  adb shell input tap "$x" "$y"
  return 1
}
# leads_back <address>: what a browser does with it, as any app or web page may. sanguity.com doesn't name the key of the app that's
# tried here, so Android is told that the person lets the app have its addresses
leads_back() {
  local open="-a android.intent.action.VIEW -c android.intent.category.BROWSABLE -c android.intent.category.DEFAULT -d '$1'"
  if [ "$(adb shell getprop ro.build.version.sdk | tr -d '\r')" -ge 31 ]; then
    adb shell pm set-app-links-user-selection --user 0 --package $app true sanguity.com
  else
    adb shell pm set-app-link --user 0 $app always
  fi
  adb shell "cmd package resolve-activity --brief $open" | grep "ConnectedActivity" > /dev/null || fail "Android doesn't give the app its address"
  adb shell "am start $open"
}
# in_browser <what it's to do>: a hospital's page is open over the app, without the network. phone_test opens the next one only once
# app-in-front is there, so nothing meant for the first page can come to the second
in_browser() {
  local browser
  until_so 60 "the browser to be in front of the app" browser_stands
  if [ "$1" = "close it" ]; then
    adb shell input keyevent KEYCODE_BACK   # once: another could come to the app. At its first start Back may not close the browser
    for _ in {1..20}; do ! was_closed || break; sleep 0.5; done
    was_closed || adb shell am force-stop "$browser"
    until_so 60 "the app to say that the page was closed" was_closed
    until_so 30 "the app to be back, with the page closed" in_front
    adb shell touch /data/local/tmp/app-in-front
  else
    leads_back 'https://sanguity.com/app/connected?code=a%2Bb&state=x'
    until_so 30 "the app to be back, with its address" in_front
  fi
}
was_closed() { grep -q 'Browser: was closed' "$said"; }
# browser_stands: whether the same screen of another app is in front twice in a row, as a browser opens one after the other. $browser
# is that app
browser_stands() {
  local now; now=$(front) && [ -n "$now" ] && [[ $now != $app/* ]] || return 1
  sleep 2
  [ "$(front)" = "$now" ] || return 1
  browser=${now%%/*}
}
front() { adb shell dumpsys activity activities | grep -E "ResumedActivity" | grep -oE '[A-Za-z0-9_.]+/[A-Za-z0-9_.$]+' | sed -n 1p; }
# What a test says, and a picture of the screen where it asks for one
pictures_of() {
  local line
  while IFS= read -r line; do
    printf '%s\n' "$line"
    if [[ $line =~ Picture:\ ([a-z-]+) ]]; then adb exec-out screencap -p < /dev/null > "$out/${BASH_REMATCH[1]}.png" || true; fi
    if [[ $line =~ Allow:\ (the camera|reminders) ]]; then allow "${BASH_REMATCH[1]}" < /dev/null; fi
    if [[ $line =~ Browser:\ (close\ it|lead\ back) ]]; then in_browser "${BASH_REMATCH[1]}" < /dev/null; fi
  done
}
adb shell rm -f /data/local/tmp/app-in-front   # a former run's
in_the_app phone_test
in_the_app first_opening_test
in_the_app reminders_test
stopped_and_again() {   # <test> <what the log may not have> <flutter's options...>: once, and after the app was stopped
  local said
  in_the_app $1 --no-uninstall "${@:3}"
  adb shell am force-stop $app
  until_so 30 "the process to stop" gone
  again=yes in_the_app $1 --no-uninstall --dart-define=OPENED_AGAIN=true "${@:3}"
  for said in "$log" $out/$1*.txt; do
    lacks "$said" -iE "$2" || fail "a name or a search was logged: $said"
  done
}
stopped_and_again timeline_test 'avery|quorvane'
stopped_and_again medications_test 'fictionamide'
in_the_app labs_test
in_the_app overview_test
for said in "$log" $out/{labs,overview}_test.txt; do
  lacks "$said" -iE 'hemoglobin|metformin|lisinopril' || fail "a lab's or a medication's name was logged: $said"
done
in_the_app documents_test
for said in "$log" $out/documents_test.txt; do
  lacks "$said" -iE 'quorvane|iron tablets' || fail "a document's name, its words or a search was logged: $said"
done
adb push testdata/page.jpg /data/local/tmp/page.jpg >/dev/null
adb shell chmod a+r /data/local/tmp/page.jpg
in_the_app scan_test --dart-define=PAGE=/data/local/tmp/page.jpg
for said in "$log" $out/scan_test.txt; do
  lacks "$said" -iE 'quorvelin|quorvane|colleague|iron tablets' || fail "a scan's title, its words or a search was logged: $said"
done
in_the_app more_test
for said in "$log" $out/more_test.txt; do
  lacks "$said" -iE 'quorvane|chest x-ray' || fail "a name or a record was logged: $said"
done
stopped_and_again adding_test 'quorvelin|zoë|biopsy'
stopped_and_again type_in_test 'quorvelin|zoë|fictionamide'
[ -f build/samples/expected.json ] || fail "the files to add aren't there: run scripts/samples.py first"
in_zone America/St_Johns   # scripts/samples.py's: the reader has the phone's
adb shell rm -rf /data/local/tmp/samples
adb push build/samples /data/local/tmp/samples >/dev/null
adb shell chmod -R a+rX /data/local/tmp/samples
# The most memory each of the readers had, as long as it's there to be asked
# shellcheck disable=SC2033   # the program adb, not android.sh's: it has a limit of its own here
(exec timeout 1600 adb shell su 0 sh) > $out/reader-memory.txt 2>/dev/null <<'SH' & measuring=$!
while sleep 0.2; do for p in $(pgrep -f com.sanguity.app:reader); do echo "$p $(grep VmHWM /proc/$p/status)"; done; done
SH
in_the_app add_test --dart-define=SAMPLES=/data/local/tmp/samples
kill $measuring 2>/dev/null || true
most=$(awk '$3 > most {most = $3} END {print int(most / 1024)}' $out/reader-memory.txt)
[ "$most" -gt 0 ] || fail "no reader's process was seen, so what read the files?"
{ echo; echo "Files added, Android:"; echo; grep -oE 'Added: .*' $out/add_test.txt | sed 's/^Added: /- /' | tr -d '\r'
  echo "- The most memory a reader's process had: $most MB"; echo; } | tee -a "$summary"
lacks "$log" -iE 'ada test|hemoglobin' || fail "the phone's log has something of a person's file"
stopped_and_again together_test 'quorvelin|zoë|hemoglobin|colleague|biopsy|requisition|abdomen|avery' \
  --dart-define=SAMPLES=/data/local/tmp/samples --dart-define=PAGE=/data/local/tmp/page.jpg

echo "== The release app"
adb uninstall $app >/dev/null 2>&1 || true   # the test's build is another app to Android: another key
limit=300 adb install "$apk"
opened=$(readies)
{ echo; echo "| Opening | Seconds to ready | Memory (PSS), MB |"; echo "|---|---|---|"; } >> "$summary"

tap_icon
# Nothing is opened yet, so no "ready" is due: the time is that of the screen, up to a few seconds late
until_so 90 "the welcome" says "$first_words" "Get started"
at=$(adb shell "date +%s.%N" | tr -d '\r')
on_screen "the welcome" "$first_words" "Get started" "Look around first" "I have a backup"
figures "the first, just installed, until the welcome shows" "$at"
start_as $name
until_so 90 "\"sanguity: ready\" (the name sent)" more_readies_than "$opened"
opened=$((opened + 1))
on_screen "the profile is made" "There are no records here yet" "$name"
pid=$(process)

# Bold text is turned on or off while the app is behind: Android then closes the app's screen and makes it anew when it's
# opened, and keeps the process
sdk=$(adb shell getprop ro.build.version.sdk | tr -d '\r')
if [ "$sdk" -ge 31 ]; then   # bold text is Android 12's
  bold=$(adb shell settings get secure font_weight_adjustment | tr -d '\r')
  adb shell input keyevent KEYCODE_HOME
  until_so 30 "the app to go behind" behind
  adb shell settings put secure font_weight_adjustment "$([ "$bold" = 300 ] && echo 0 || echo 300)"
  sleep 3
  tap_icon
  opening "Android had closed the screen, not the process" "There are no records here yet" "$name"
  same_process "after Android closed the screen"
fi

# Back. Newer Androids only hide the screen then, so no other "ready" is due
adb shell input keyevent KEYCODE_BACK
until_so 30 "the app to go behind" behind
sleep 3
if adb shell dumpsys activity activities | grep "ActivityRecord{.* $app/" >/dev/null; then
  echo "Back: Android $(adb shell getprop ro.build.version.release | tr -d '\r') hid the screen"
  tap_icon
  on_screen "after Back" "There are no records here yet" "$name"
  [ "$(readies)" = "$opened" ] || fail "the screen was only hidden, and yet it opened the engine again"
else
  echo "Back: Android $(adb shell getprop ro.build.version.release | tr -d '\r') closed the screen"
  tap_icon
  opening "after Back" "There are no records here yet" "$name"
fi
in_front || fail "the app isn't in front after Back"
same_process "after Back"

adb shell am force-stop $app
until_so 30 "the process to stop" gone
tap_icon
opening "after the app was stopped" "There are no records here yet" "$name"
[ "$(process)" != "$pid" ] || fail "the process wasn't stopped"

echo "== Other time zones"
bash scripts/build_sender.sh "$carried/sender.apk"
adb install "$carried/sender.apk"
# send <how>: the other app sends something (scripts/sender/Sender.java). The flags: another of its screens each time
send() { adb shell am start -f 0x18000000 -n com.sanguity.sender/.Sender --es how "$1"; }

# The engine's day, by the name it gives a backup: all it says of it for now
offers() {
  says "Sanguity-backup-$1.sanguity" && return
  tap '"Make a backup"' || tap '"Backups"' || tap "$initial" || true
  return 1
}
adb shell settings put global auto_time 0
evening=$(TZ=America/New_York date +%Y-%m-%d); next=$(date -d "$evening + 1 day" +%Y-%m-%d)
in_zone America/New_York
late=$(TZ=America/New_York date -d "$evening 23:30" +%s)
adb shell su 0 date "@$late" >/dev/null
off=$(($(adb shell date +%s | tr -d '\r') - late))   # Android 9 takes such a time for the zone's own, hours away from it
[ ${off#-} -lt 60 ] || adb shell su 0 date "@$((late - off))" >/dev/null
off=$(($(adb shell date +%s | tr -d '\r') - late))
[ ${off#-} -lt 60 ] || fail "the phone's clock is $off s away from 23:30 in New York"
adb shell am force-stop $app
until_so 30 "the process to stop" gone
tap_icon
opening "at 23:30 in New York, when it's tomorrow in UTC" "There are no records here yet" "$name"
until_so 90 "a backup of the evening, $evening" offers "$evening"
adb exec-out screencap -p > $out/day-evening.png
pid=$(process)
# back_in <zone> <day> <command...>: the app is left, the phone goes there, and the command returns to the app: the same one,
# still open
back_in() {
  adb shell input keyevent KEYCODE_BACK   # from Android's save sheet
  on_screen "back from the save sheet" "Backups" "Make a backup"
  adb shell input keyevent KEYCODE_HOME
  until_so 30 "the app to go behind" behind
  in_zone "$1"
  "${@:3}"
  on_screen "back, in $1" "Backups" "Make a backup"
  until_so 90 "a backup of $2, the day in $1" offers "$2"
  adb exec-out screencap -p > "$out/day-${1#*/}.png"
  same_process "back, in $1"
  [ "$(readies)" = "$opened" ] || fail "the engine was opened again for another time zone"
}
back_in Asia/Tokyo "$next" tap_icon
back_in America/New_York "$evening" tap_icon
# asks_whose: the app asks whose records the files are that were sent, before anything else
asks_whose() { mentions 'Sent by another app:'; }
# ... and takes an answer: a tap just as it comes is taken for one that was meant for what was there before
takes_answer() { sleep 2; }
turn_down() { tap 'Don.{1,6}t add"'; }
send_and_turn_down() {
  send one
  until_so 60 "the question whose records these are" asks_whose
  takes_answer
  until_so 30 "\"Don't add\"" turn_down
}
# Another app brings it back too: with a file, and by starting the app's screen itself, where the first one is shown
back_in Asia/Tokyo "$next" send_and_turn_down
back_in America/New_York "$evening" send inside
adb shell input keyevent KEYCODE_BACK
lacks "$log" "time zone isn't known" || fail "Python doesn't know the phone's time zone"

echo "== Files from another app"
tmp=/data/data/$app/files/sanguity/tmp
home="There are no records here yet"   # Today, of records with nothing in them
begun() { ! gone; }
stopped() { adb shell am force-stop $app; until_so 30 "the process to stop" gone; }
# The lots that were copied: a folder each. The app holds one until the question whose it is has its answer
lots() { adb shell "su 0 ls $tmp" | tr -d '\r' | grep '^adding' | grep -v '\.part$' || true; }
one_lot() { [ "$(lots | wc -l)" = 1 ]; }
no_lot() { local it; it=$(lots); [ -z "$it" ] || fail "$1: $it"; }
holds() {   # <n of the file...>: the lot has just these, whole
  local lot n i=0; lot=$tmp/$(lots)
  for n in "$@"; do
    [ "$(adb shell "su 0 cat $lot/$i" | tr -d '\r')" = "Quorvelin $n" ] || fail "file $i isn't the one that was sent"
    i=$((i + 1))
  done
  [ "$(adb shell "su 0 ls $lot" | wc -l)" = $# ] || fail "the lot has more files than were sent"
}
# locked_with_it: the app asks for the PIN, and until then nothing is copied, nor is the file's name anywhere
locked_with_it() {
  until_so 90 "Android to ask for the PIN" asks_pin
  sleep 5
  look
  lacks "$screen" -iE "quorvelin|\b$name\b" || fail "locked, and yet a screen reader gets the file's name, or whose records they are"
  no_lot "copied while the app was locked"
}
# leave: whether the app has its own leave to read what the other app sent
leave() { adb shell dumpsys activity permissions | grep -F 'content://com.sanguity.sender' >/dev/null; }
no_leave() { local now; now=$(adb shell dumpsys activity permissions) && ! grep -qF 'content://com.sanguity.sender' <<<"$now"; }
# Something sent meanwhile can have taken Android's prompt away
asks_or_unlock() { asks_pin || { tap '"Unlock"' || true; return 1; }; }
unlock() {
  until_so 60 "Android to ask for the PIN, or Unlock" asks_or_unlock
  type_pin
}
home_again() {
  unlock
  until_so 90 "$home" says "$home" "$name"
}
# With files that were sent, the question whose they are is over the records
question_again() {
  unlock
  until_so 90 "the question whose records these are" asks_whose
  mentions Quorvelin || fail "the question doesn't name the file"
}
until_so 120 "a PIN, without Android's own lock screen" has_pin

for how in one two view; do
  stopped
  send $how
  locked_with_it
  leave || fail "the app has no leave of its own to read the file ($how)"
  question_again
  until_so 60 "the lot to be copied ($how)" one_lot
  until_so 30 "the leave to read it to be given back ($how)" no_leave
  if [ $how = two ]; then holds 1 2; else holds 1; fi
  echo "Sent to the app while it was closed and locked ($how): copied once it was open"
done

# Another app starts the app's screen itself: in that app's own task, and in a second one. There's only ever the first screen,
# which keeps its lot: a new one would have deleted it as it began. What came along isn't taken, nor what Flutter would read:
# it would end the app for an engine it doesn't know
screens() { adb shell dumpsys activity activities | grep -cE "Hist +#[0-9]+: .*$app/\.MainActivity" || true; }
only_screen() { in_front && [ "$(screens)" = 1 ]; }
opened=$(readies) lot=$(lots) pid=$(process)
[ "$(screens)" = 1 ] || fail "the app's screens can't be counted: $(screens)"
for how in inside beside leaves extras; do
  send $how
  sleep 3
  until_so 30 "the app's one screen to be in front ($how)" only_screen
  sleep 3
  [ "$(readies)" = "$opened" ] || fail "a second screen opened the engine ($how)"
  [ "$(lots)" = "$lot" ] || fail "the lot isn't the same any more ($how)"
done
same_process "after another app started the screen"

# Android names a task by the app that began it, or by the screen where that app has no name for its tasks, as this one
in_own_task() {
  local now id
  now=$(adb shell dumpsys activity activities) || return 1
  id=$(grep -oE "Hist +#[0-9]+: ActivityRecord\{[^}]* $app/\.MainActivity t[0-9]+" <<<"$now" | grep -oE '[0-9]+$' | head -1)
  [ -n "$id" ] && grep -E "Task(Record)?\{[^}]* #$id [^}]*I=$app/\.MainActivity" <<<"$now" >/dev/null
}
# How often the app started its own screen, without a file
own_starts() { grep -cE "START u0 \{[^}]*flg=0x10000000 cmp=$app/\.MainActivity.* from uid 1[0-9]{4}" "$log" || true; }
echo "Until now the app started its own screen $(own_starts) times"
for how in inside leaves extras; do
  stopped
  starts=$(own_starts)
  send $how
  locked_with_it
  [ "$(screens)" = 1 ] || fail "there are $(screens) of the app's screens, begun by another app ($how)"
  in_own_task || fail "the app's screen is in another app's task ($how)"
  starts=$(($(own_starts) - starts))
  [ $starts -le 1 ] || fail "the app started its own screen $starts times ($how)"
  home_again
  adb shell input keyevent KEYCODE_HOME
  until_so 30 "the app to go behind" behind
  tap_icon
  until_so 30 "the icon to open the app ($how)" only_screen
  until_so 60 "$home, by the icon ($how)" says "$home" "$name"
  sleep 5
  no_lot "a file came by another way than SentActivity ($how)"
  echo "Started by another app while it was closed ($how): in a task of its own, and the icon opens it"
done

# Closed at the lock, with a file that waits. Android 9 to 11 always ends the screen at Back, and later ones do if a share
# opened it, not the icon: the file goes then, and the leave to read it. The next opening says so, and takes the next file
leave_app() { in_front || asks_pin || return 0; adb shell input keyevent KEYCODE_BACK; sleep 2; return 1; }
stopped
send one
locked_with_it
until_so 60 "the app to be left" leave_app
sleep 3
if [ "$(screens)" = 0 ]; then
  until_so 30 "the leave to read the file to be given back, as the screen is closed" no_leave
  pid=$(process)
  [ -n "$pid" ] || fail "Android ended the process too, so nothing can be said of the file"
  tap_icon
  unlock
  until_so 90 "the app to say that the file is gone" mentions "Some files that were sent to Sanguity weren.{1,6}t kept. Send them again."
  until_so 30 "OK" tap '"OK"'
  until_so 60 "$home" says "$home" "$name"
  no_lot "the file that was dropped is there all the same"
  same_process "opened again after a file was dropped"
  send one
  until_so 60 "the question about the file that was sent again" asks_whose
  until_so 60 "it to be copied" one_lot
  holds 1
  echo "Closed with a file that waits: the leave to read it is given back, the next opening says that it's gone, and it can be sent again"
else
  leave || fail "the file still waits, and the leave to read it is gone"
fi

# Android makes the screen anew: the lot goes, as nobody answered, and the file isn't sent another time
if [ "$sdk" -ge 31 ]; then   # as above
  stopped
  send one
  question_again
  until_so 60 "the lot to be copied" one_lot
  opened=$(readies)
  adb shell input keyevent KEYCODE_HOME
  until_so 30 "the app to go behind" behind
  adb shell settings put secure font_weight_adjustment "$([ "$bold" = 300 ] && echo 300 || echo 0)"
  sleep 3
  tap_icon
  home_again
  until_so 90 "\"sanguity: ready\" (made anew after a file)" more_readies_than "$opened"
  sleep 10
  no_lot "the file was sent a second time"
fi

# Sent, and the app ended behind another before anybody unlocked it: the file waits all the same
stopped
send one
locked_with_it
adb shell input keyevent KEYCODE_HOME
until_so 30 "the app to go behind" behind
sleep 2
adb shell am kill $app
until_so 30 "the app to be ended" gone
tap_icon
until_so 90 "Android to ask for the PIN" asks_pin
if gone; then   # Android 9 and 10 still show the ended app's prompt. It opens nothing: the app begins, and asks for itself
  adb shell input text $pin
  adb shell input keyevent KEYCODE_ENTER
  until_so 30 "the app to begin" begun
fi
locked_with_it
question_again
until_so 60 "the lot to be copied, after the app was ended" one_lot
holds 1

# From the recent apps, where Android 9 to 11 starts a closed app with the intent it had: the file isn't sent another time
from_recents() {
  local size
  adb shell input keyevent KEYCODE_APP_SWITCH
  sleep 3
  size=$(adb shell wm size | tr -d '\r' | sed -nE 's/^Physical size: //p')
  adb shell input tap $((${size%x*} / 2)) $((${size#*x} / 2))
  sleep 3
  in_front || asks_pin   # Android 9 and 10 ask on a screen of their own
}
stopped
send one
question_again
until_so 60 "the lot to be copied" one_lot
adb shell am force-stop com.sanguity.sender   # or Back would show it, and it would be the first of the recent apps
adb shell input keyevent KEYCODE_BACK
until_so 30 "a line that leads back to the question" mentions 'Sent to Sanguity: '
one_lot || fail "the files went with the question"
adb shell input keyevent KEYCODE_BACK
until_so 30 "the app to go behind" behind
adb shell input keyevent KEYCODE_HOME
sleep 2
adb shell am kill $app
until_so 30 "the app to be ended" gone
echo "Of the app's screens, Android kept $(screens)"
until_so 60 "the app to come from the recent apps" from_recents
home_again
sleep 10
no_lot "opened from the recent apps, it was sent the file again"

# What must be refused, and not end the app: the app says why, and then takes a good file, sent next
refused() {   # <what> <a pattern of what the app says>
  locked_with_it
  send one
  unlock
  until_so 60 "the app to say why it wasn't taken ($1)" mentions "$2"
  until_so 30 "OK" tap '"OK"'
  until_so 60 "the question about the good file" asks_whose
  until_so 60 "the good file to be copied" one_lot
  holds 1
  echo "Refused: $1"
}
stopped
send words
refused words "What was sent to Sanguity has no file in it"
stopped
send own
refused own "Sanguity couldn.{1,6}t copy that"
stopped
there /data/data/$app/no_backup/data-key || fail "the key isn't where it's looked for"
adb shell am start -a android.intent.action.VIEW -t application/json -d "file:///data/data/$app/no_backup/data-key" -n $app/.SentActivity
refused "a file of the app's own, by its path" "Sanguity couldn.{1,6}t copy that|has no file in it"

echo "== A hospital's answer that nobody waits for"
# The app closed, behind, and in front: it isn't opened, nothing shows, and it stays as it is
stray='https://sanguity.com/app/connected?code=x&state=y'
stopped
leads_back "$stray"
sleep 5
[ "$(screens)" = 0 ] || fail "an address nobody waits for opened the app"
tap_icon
home_again
pid=$(process) opened=$(readies)
adb shell input keyevent KEYCODE_HOME
until_so 30 "the app to go behind" behind
leads_back "$stray"
sleep 5
behind || fail "an address nobody waits for brought the app to the front"
tap_icon
until_so 60 "$home" says "$home" "$name"
leads_back "$stray"
sleep 3
on_screen "after an address nobody waits for" "$home" "$name"
same_process "after an address nobody waits for"
[ "$(readies)" = "$opened" ] || fail "an address nobody waits for had the engine opened again"

echo "== Files from another app, for one of two people"
stopped
send labs
question_again
takes_answer
until_so 30 "someone new" tap '"For someone new"'
until_so 30 "the name's field" tap 'class="android.widget.EditText"'
adb shell input text Ada
until_so 30 "the name in the field" says "Ada"
until_so 30 "the Add button" tap '"Add"'
until_so 120 "what's in the file" mentions '1 new record' 'Ferritin' 'Ada'
adb exec-out screencap -p > $out/sent-review.png
no_lot "the files are on the phone still, once the engine has them"
sleep 2   # until then a tap is taken for one that was meant for what was there before
until_so 30 "\"Don't add\"" turn_down
until_so 30 "the question before it's turned down" mentions '"Stop adding"'
sleep 2   # what loses something takes no tap in the question's first second
until_so 30 "\"Stop adding\"" tap '"Stop adding"'
until_so 30 "Ada's records" mentions "\"$home\"" '"Ada, whose records these are\.'
send labs   # each lot is asked about, and nobody is chosen beforehand
until_so 60 "the question, with two people" mentions 'Whose records are these' "$name" Ada 'Someone new'
takes_answer
adb exec-out screencap -p > $out/sent-whose.png
until_so 30 "$name" tap "\"$name\""
until_so 120 "what's in the file" mentions '1 new record' 'Ferritin' "$name"
sleep 2
until_so 30 "the button that adds it" tap '"Add 1 record"'
until_so 60 "that it was added" mentions '1 record added'
adb exec-out screencap -p > $out/sent-added.png

lacks <(grep -aE " flutter *: |sanguity\.app" "$log") -i quorvelin || fail "the app logged the file's name"
adb uninstall com.sanguity.sender
adb shell locksettings clear --old $pin

versions=$(grep -oE 'Python 3\.[0-9.]+, SQLite .*' "$log" | tail -1) || fail "the engine's versions aren't in the log"
{ echo; echo "$versions"; } | tee -a "$summary"
no_crash --tried
echo OK
