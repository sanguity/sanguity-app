#!/usr/bin/env bash
# The pictures for the stores: the app as it is, with a made-up person's records (scripts/store_records.py), in the steps of
# integration_test/store_pictures_test.dart. In two parts, for either phone:
#   bash scripts/store_pictures.sh build iphone|android   the app with those steps, after scripts/package_python.sh
#   bash scripts/store_pictures.sh take iphone|android    on the simulated phone: the pictures, as they are, in out/<phone>/
# The iPhone's are of two, which take's third word tells apart: large, 6.9 inches, as nothing said, and medium, 6.3
# scripts/finish_store_pictures.py then looks at them, and makes them what the stores take. Not for a phone or a Mac of your own:
# any copy of the app goes, with its records, and the clock, the time zone and the status bar stay changed.
#
# Nothing of the app's own shield is off here, nor needed: the iPhone's cover comes only as the app is left, and from Android 13
# the app hides itself from the list of recent apps alone, so a picture of it in front can be taken by whoever holds the phone.
set -euo pipefail
cd "$(dirname "$0")/.."
do=${1:-} on=${2:-} size=${3:-large}
case $on in iphone) store=$PWD/build/store ;; android) store=/data/local/tmp/store ;; *) echo "Usage: $0 build|take iphone|android" >&2; exit 2 ;; esac
test=integration_test/store_pictures_test.dart

if [ "$do" = build ]; then
  # shellcheck source=scripts/env.sh
  source scripts/env.sh
  if [ "$on" = iphone ]; then
    flutter build ios --simulator --debug -t $test --dart-define=STORE="$store"
  else
    flutter build apk --debug --target-platform android-x64 -t $test --dart-define=STORE="$store"
  fi
  exit
fi
[ "$do" = take ] || { echo "Usage: $0 build|take iphone|android" >&2; exit 2; }
case $size in large) model='Pro Max' ;; medium) model=Pro ;; *) echo "large or medium" >&2; exit 2 ;; esac
[ "$on" = android ] && taken=out/android || taken=out/iphone-$size
rm -rf build/store "$taken"
mkdir -p build/store "$taken"

if [ "$on" = android ]; then
  # shellcheck source=scripts/android.sh
  source scripts/android.sh
  begin
  zone=America/New_York; in_zone $zone
  day=$(TZ=$zone date +%F)
  adb shell settings put global auto_time 0
  clock_is 09:30   # so that what was due at 8 is taken, and the rest still to come
  # The status bar in Android's own demo mode, which is for pictures: the time and a full battery, no notifications. No Wi-Fi: this
  # Android draws it twice then
  demo() { adb shell am broadcast -a com.android.systemui.demo -e command "$@" >/dev/null; }
  shot() { adb exec-out screencap -p > "$1"; }
  # What's sent before Android has seen that it's allowed does nothing, and nothing says so. So it's in that mode once the picture
  # changes with the time it's told, and changes back
  in_demo() {
    adb shell input keyevent KEYCODE_HOME   # a menu of the home screen, opened as the phone was unlocked, hides the bar
    demo enter
    demo clock -e hhmm 0941; sleep 1; shot build/store/one.png
    demo clock -e hhmm 1234; sleep 1; shot build/store/other.png
    demo clock -e hhmm 0941; sleep 1; shot build/store/again.png
    cmp -s build/store/one.png build/store/again.png && ! cmp -s build/store/one.png build/store/other.png
  }
  adb shell settings put global sysui_demo_allowed 1
  until_so 120 "the status bar to be in Android's demo mode" in_demo
  demo battery -e level 100 -e plugged false
  demo network -e airplane hide -e mobile hide -e wifi hide
  demo notifications -e visible false
  looks() { adb shell cmd uimode night "$([ "$1" = dark ] && echo yes || echo no)" >/dev/null; }
  did() { adb shell "touch $store/$1.done && chmod a+r $store/$1.done"; }
  said() { sed -nE 's/^.* flutter *: //p' "$log" | tr -d '\r'; }
  python3 scripts/store_records.py "$day"
  adb shell "rm -rf $store && mkdir $store && chmod 755 $store"
  adb push build/store/*.zip $store/ >/dev/null
  adb shell "chmod a+r $store/*.zip"
  limit=300 adb install -r build/app/outputs/flutter-apk/app-debug.apk >/dev/null
  adb shell pm grant $app android.permission.POST_NOTIFICATIONS   # so that it needn't ask for reminders
  tap_icon
else
  log=out/iphone-$size-log.txt
  phone=$(xcrun simctl list devices available -j | python3 -c "
import json, re, sys
phones = [([int(n) for n in re.findall(r'\d+', runtime.split('.')[-1])], d['name'], d['udid'])
          for runtime, devices in json.load(sys.stdin)['devices'].items() if '.iOS-' in runtime
          for d in devices if re.fullmatch(r'iPhone \d+ $model', d['name'])]
ios, name, udid = max(phones)
print(name, 'with iOS', '.'.join(map(str, ios)), file=sys.stderr)
print(udid)")
  # A simulated iPhone has the Mac's clock and its zone. The clock stays, as others go by it: the zone is one where it's morning,
  # so that what was due at 8 is taken, and the rest still to come
  zone=$(python3 -c "
import datetime, zoneinfo
for zone in '''Pacific/Pago_Pago Pacific/Honolulu America/Anchorage America/Los_Angeles America/Phoenix America/Denver America/Chicago
               America/Costa_Rica America/New_York America/Panama America/Puerto_Rico America/Halifax America/Argentina/Buenos_Aires
               America/Noronha Atlantic/Cape_Verde Africa/Abidjan Africa/Lagos Africa/Johannesburg Africa/Nairobi Asia/Dubai
               Asia/Karachi Asia/Dhaka Asia/Bangkok Asia/Singapore Asia/Tokyo Australia/Brisbane Pacific/Guadalcanal
               Pacific/Tarawa'''.split():
    now = datetime.datetime.now(zoneinfo.ZoneInfo(zone))
    if 8 * 60 + 25 <= now.hour * 60 + now.minute < 9 * 60 + 25:
        print(zone)
        break")
  [ -n "$zone" ] || { echo "FAIL: it's morning nowhere" >&2; exit 1; }
  echo "Zone: $zone"
  sudo ln -sf "/var/db/timezone/zoneinfo/$zone" /etc/localtime
  xcrun simctl boot "$phone"
  xcrun simctl bootstatus "$phone" >/dev/null
  xcrun simctl status_bar "$phone" override --time 9:41 --dataNetwork wifi --wifiMode active --wifiBars 3 \
    --cellularMode active --cellularBars 4 --batteryState discharging --batteryLevel 100
  shot() { xcrun simctl io "$phone" screenshot --type=png --mask=ignored "$1" >/dev/null 2>&1; }
  looks() { xcrun simctl ui "$phone" appearance "$1"; }
  did() { touch "$store/$1.done"; }
  said() { LC_ALL=C sed -nE 's/^.* flutter: //p' "$log"; }
  fail() { echo "FAIL: $*" >&2; shot out/failed-$size.png || true; said | tail -60 >&2; exit 1; }
  (exec xcrun simctl spawn "$phone" log stream --style compact --predicate 'process == "Runner"') > "$log" 2>&1 & logging=$!
  trap 'kill "$logging" 2>/dev/null || true; xcrun simctl shutdown "$phone" || true' EXIT
  python3 scripts/store_records.py "$(TZ=$zone date +%F)"
  for _ in {1..120}; do [ ! -s "$log" ] || break; sleep 0.5; done
  xcrun simctl uninstall "$phone" com.sanguity.app 2>/dev/null || true
  xcrun simctl keychain "$phone" reset
  xcrun simctl install "$phone" build/ios/iphonesimulator/Runner.app
  xcrun simctl launch "$phone" com.sanguity.app >/dev/null
fi

# still_shot <file>: a picture, once two of them 8 seconds apart are the same: what the phone itself lays over the app, such as the
# iPhone's "Ready for Apple Intelligence", goes after some 5 seconds
still_shot() {
  local try
  shot "$1" || return 1
  for try in 1 2 3 4 5 6 7 8; do
    sleep 8
    shot "$1.next" || return 1
    if cmp -s "$1" "$1.next"; then rm "$1.next"; return 0; fi
    echo "Something moved, try $try"
    mv "$1.next" "$1"
  done
  return 1
}
done_with=" " end=$((SECONDS + 1200))
# (Not until Flutter says that the test passed: a simulated iPhone may turn on what a screen reader needs meanwhile, which Flutter
# takes for something the test left on)
until said | grep -xF 'Store: over' >/dev/null; do
  [ $SECONDS -lt $end ] || fail "it took over 20 minutes"
  if said | grep -F 'Some tests failed' >/dev/null; then said | tail -60 >&2; fail "it stopped on the way: see above"; fi
  for name in $(said | sed -nE 's/^Store: ([a-z-]+)$/\1/p'); do
    [[ $done_with != *" $name "* ]] || continue
    case $name in
      look-*) looks "${name#look-}" ;;
      *) still_shot "$taken/$name.png" || fail "no picture, or it never stood still: $name" ;;
    esac
    did "$name"
    done_with+="$name "
    echo "$name"
  done
  sleep 0.5
done
