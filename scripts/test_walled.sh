#!/usr/bin/env bash
# Trial: runs every reader on the simulated phone adb is connected to (android/.../Trial.kt), and compares the answers
# with Linux's. Usage: bash scripts/test_walled.sh <apk> <the same without the internet permission> <Linux's lines>
set -uo pipefail
cd "$(dirname "$0")/.."
app=com.sanguity.app; out=out; log=$out/logcat.txt
mkdir -p $out
bad=0
until_so() {   # until_so <seconds> <what for> <command...>
  local end=$((SECONDS + $1)) seconds=$1 what=$2; shift 2
  until "$@"; do
    [ $SECONDS -lt $end ] || { echo "FAIL: waited $seconds s for $what" >&2; bad=1; return 1; }
    sleep 0.5
  done
}
said() { [ "$(grep -c "$1" "$log")" -ge "${2:-1}" ]; }
process() { adb shell pidof $app | tr -d '\r'; }
look() { adb shell "uiautomator dump /sdcard/screen.xml >/dev/null 2>&1 && cat /sdcard/screen.xml" 2>/dev/null | sed 's/></>\n</g' > $out/screen.xml; }
says() { look; grep -qF "\"$1\"" $out/screen.xml; }
tap() {
  look
  local box; box=$(grep -m1 -E "$1" $out/screen.xml | sed -nE 's/.*bounds="\[([0-9]+),([0-9]+)\]\[([0-9]+),([0-9]+)\]".*/\1 \2 \3 \4/p')
  [ -n "$box" ] || return 1
  # shellcheck disable=SC2086
  set -- $box; adb shell input tap $((($1 + $3) / 2)) $((($2 + $4) / 2))
}

adb shell settings put global hide_error_dialogs 1
adb shell svc power stayon true
echo "Android $(adb shell getprop ro.build.version.release), kernel $(adb shell uname -r), SELinux $(adb shell getenforce)"
python3 scripts/samples.py health $out/big.xml 66
adb push $out/big.xml /data/local/tmp/big.xml && adb shell chmod 644 /data/local/tmp/big.xml
rm $out/big.xml
# Something on the network for a reader to try to reach: this machine, 10.0.2.2 to the simulated phone
mkdir -p $out/empty; python3 -m http.server 8765 --bind 127.0.0.1 --directory $out/empty >/dev/null 2>&1 & server=$!
adb logcat -G 16M; adb logcat -c
adb logcat -b main,system,crash,events -v epoch > "$log" & logging=$!
trap 'kill $logging $server 2>/dev/null' EXIT

open_app() {   # open_app <how many times it's been ready>
  adb shell am start -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -n $app/.MainActivity >/dev/null
  until_so 120 "the app to be ready" said 'flutter *: sanguity: ready' "$1"
}
adb install "$1" || exit 1
open_app 1
pid=$(process); echo "The app's process: $pid"
adb shell am broadcast -n $app/.TrialReceiver --es "do" all
until_so 1500 "the trial to end" said 'walled *: TRIAL DONE all'
echo "== Memory, as Android counts it"; adb shell dumpsys meminfo $app | grep -E "TOTAL PSS|TOTAL RSS"
echo "== The app, after all that: its process was $pid and is $(process)"
[ "$(process)" = "$pid" ] || bad=1
until_so 60 "the name's field" tap 'class="android.widget.EditText"' && adb shell input text Ben
until_so 30 "the Start button" tap '"Start"'
until_so 60 "the profile" says "Records kept on this phone" && says Ben && echo "It made a profile and shows it"
adb exec-out screencap -p > $out/after.png

echo "== The same app without the internet permission"
adb uninstall $app; adb install "$2" && open_app 2 && adb shell am broadcast -n $app/.TrialReceiver --es "do" noperm
until_so 200 "its checks to end" said 'walled *: TRIAL DONE noperm'

adb root >/dev/null; adb wait-for-device
adb shell dmesg 2>/dev/null | grep avc > $out/dmesg-avc.txt
kill $logging $server 2>/dev/null
grep -E "^ *[0-9.]+ +[0-9]+ +[0-9]+ I walled *: " "$log" | sed -E 's/^ *([0-9.]+) +[0-9]+ +[0-9]+ I walled *: /\1 /' > $out/walled.txt
grep -E "avc: +denied" "$log" | grep -E "isolated_app|sanguity|reader|walled" > $out/avc.txt
grep -E "am_kill|Killing [0-9]+:com.sanguity|isolated not needed|Process com.sanguity.* (has died|exited)|F DEBUG|F libc|AndroidRuntime|lowmemorykiller.*sanguity|flet.python" "$log" > $out/system.txt
echo "== Everything the trial said"; cut -c1-1500 $out/walled.txt
echo "== What SELinux refused"; sed -E 's/.*(avc:.*)/\1/; s/(pid|ino|dev|bug|app)=[^ ]+ ?//g; s/audit\([^)]*\)//' $out/avc.txt | sort | uniq -c | sort -rn | head -60
echo "== What the system said"; cut -c1-300 $out/system.txt | tail -80
echo "== Compared with Linux"; python3 scripts/compare.py "$3" $out/walled.txt || bad=1
exit $bad
