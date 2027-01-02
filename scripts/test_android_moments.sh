#!/usr/bin/env bash
# The app ended at bad moments, and the phone full (scripts/moments.sh), on the simulated Android phone adb is connected to. Not
# for a phone of your own, as scripts/test_android.sh, and as there it needs a shell that can be root.
# Usage: bash scripts/test_android_moments.sh     (after scripts/package_python.sh Android and scripts/samples.py)
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck source=scripts/android.sh
source scripts/android.sh
# shellcheck source=scripts/env.sh
source scripts/env.sh
# shellcheck source=scripts/moments.sh
source scripts/moments.sh
[ -f build/samples/expected.json ] || fail "the files to add aren't there: run scripts/samples.py first"
files=/data/data/$app/files/moments filler=/data/local/tmp/filler samples=/data/local/tmp/samples
moments_folder() {
  # As the app's own user, or it couldn't write there
  adb shell run-as $app mkdir -p files/moments/next
}
moments_next() { adb shell "echo $2 | run-as $app sh -c 'cat > files/moments/next/$1'"; }
begun() { pid=$(process); [ -n "$pid" ]; }
moments_open() {
  adb shell am force-stop $app
  until_so 30 "the process to stop" gone
  tap_icon
  until_so 30 "the app to begin" begun
}
moments_gone() { [ "$(process)" != "$pid" ]; }
moments_said() { LC_ALL=C grep -a ' flutter *: ' "$log"; }
moments_go_on() { adb shell su 0 rm "$files/hold"; }
# By a loop on the phone itself, as a fast one reads the file in the time adb takes to ask twice. The engine puts a limit on the
# memory of the reader's process just before it takes the file (server/reader.py), and Android has none there: so that says that
# Python is up and at the file, not only that the process is. A fifth of a second later it's in the middle of it. The time printed
# is its thread's own, in hundredths of a second of a processor
moments_reader() {
  local worked
  worked=$(adb shell su 0 sh <<SH | tr -d '\r'
rm $files/hold
n=0
while [ \$n -lt 400 ]; do
  n=\$((n + 1))
  sleep 0.05
  [ -e $files/reading ] || continue
  for p in \$(pgrep -f $app:reader); do
    grep -q '^Max address space *[0-9]' /proc/\$p/limits || continue
    sleep 0.2
    for t in /proc/\$p/task/*; do
      [ "\$(cat \$t/comm)" = reader ] || continue
      cat \$t/stat && rm $files/reading && exit
    done
  done 2>/dev/null
done
SH
  )
  [ -n "$worked" ] || fail "nobody saw the reader at the file"
  echo "The reader has the file, and has had $(awk '{print $14 + $15}' <<<"$worked") hundredths of a second of a processor"
}
# In KB, what the phone has left for apps: root itself may have more
left() { adb shell df -k /data | tr -d '\r' | awk 'END {print $4}'; }
moments_room() {
  local want=$1 now n=0 try
  if [ "$want" = all ]; then
    # (the phone may have made some of its own since it was filled)
    if adb shell "su 0 sh -c 'ls $filler*'" >/dev/null 2>&1; then echo "Room left until now: $(left) KB"; fi
    adb shell "su 0 sh -c 'rm -f $filler*'"
    return
  fi
  want=$((want * 1024))
  # More than one file, as the phone writes its own things meanwhile, or lets go of some: it's full once it's found so three
  # times in a row, and the last of them counts: one more look after it found 1 MB more
  local full=0
  for try in $(seq 24); do
    now=$(left)
    if [ "$now" -le $((want + 256)) ]; then
      full=$((full + 1))
      if [ $full = 3 ]; then break; fi
      sleep 0.3
      continue
    fi
    full=0
    n=$((n + 1))
    adb shell "su 0 fallocate -l $(((now - want) * 1024)) $filler-$try" >/dev/null 2>&1 || true
  done
  echo "Room left: $now KB, after $n files"
  if [ $full -lt 3 ]; then fail "the phone won't be filled: $now KB are left"; fi
}

echo "== The app ended at bad moments, and the phone full"
begin
trap 'moments_room all || true; ended' EXIT   # the room is the phone's own, not only the app's
flutter build apk --debug --target-platform android-x64 -t integration_test/moments.dart \
  --dart-define=SAMPLES=$samples --dart-define=PAGE=/data/local/tmp/page.jpg
adb shell rm -rf $samples
adb push build/samples $samples >/dev/null
adb push testdata/page.jpg /data/local/tmp/page.jpg >/dev/null
adb shell chmod -R a+rX $samples /data/local/tmp/page.jpg
limit=300 adb install build/app/outputs/flutter-apk/app-debug.apk
all_moments
no_crash
echo OK
