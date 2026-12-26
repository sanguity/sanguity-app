#!/usr/bin/env bash
# On the simulated Android phone adb is connected to, in flight mode: whether what reads a person's file is walled off from the
# app's records, its key and the network, new for each job, and gone when it's stopped. It tries the app as it's released, but for
# the check's own jobs, put in this copy: the check is a package of its own that Android runs inside the app
# (scripts/reader_check/). Not for a phone of your own: any copy of the app on it goes first, with its records. It needs an emulator without Google Play, whose shell can be root.
# Usage: bash scripts/test_android_reader.sh <release apk, or an app bundle>
# An app bundle is installed as Google Play does, in several packages, by $BUNDLETOOL (its .jar). It needs the Android SDK with an
# NDK, Java and uv. Leaves the phone's log in out/, and the figures in $GITHUB_STEP_SUMMARY.
set -euo pipefail
package=${1:?Usage: $0 <release apk, or an app bundle>}
cd "$(dirname "$0")/.."
# shellcheck source=scripts/android.sh
source scripts/android.sh
kind=${package##*.}
log=$out/reader-$kind-logcat.txt said=$out/reader-$kind.txt
work=$(mktemp -d)
key=$work/key
tools=$(find "$ANDROID_HOME/build-tools" -mindepth 1 -maxdepth 1 | sort -V | tail -1)

begin
# Android runs the check inside the app only if one key signed both: so both get one made for this run
keytool -genkeypair -keystore "$key" -storepass android -keypass android -alias check -keyalg RSA -keysize 2048 -validity 30 \
  -dname CN=check 2>/dev/null
bash scripts/reader_check/build.sh "$work/check.apk" "$key"
# with_hello <the app> <its assets' folder in it>: the check's own jobs, put before what the reader runs (reader_hello.py)
with_hello() {
  local at=$2/reader/app
  mkdir -p "$work/more/$at"
  unzip -p "$1" "$at/reader_start.pyc" > "$work/more/$at/reader_start_app.pyc"
  uv run --no-project --python 3.14 python -I -c 'import py_compile, sys; py_compile.compile(sys.argv[1], sys.argv[2], doraise=True,
invalidation_mode=py_compile.PycInvalidationMode.UNCHECKED_HASH)' scripts/reader_check/reader_hello.py "$work/more/$at/reader_start.pyc"
  (cd "$work/more" && zip -q0X "$1" "$at/reader_start.pyc" "$at/reader_start_app.pyc")
}
cp "$package" "$work/app.$kind"
if [ "$kind" = aab ]; then
  with_hello "$work/app.aab" base/assets
  java -jar "${BUNDLETOOL:?the path of bundletool\'s .jar}" build-apks --bundle "$work/app.aab" --output "$work/app.apks" --connected-device \
    --adb "$(type -P adb)" --ks "$key" --ks-pass pass:android --ks-key-alias check
  java -jar "$BUNDLETOOL" install-apks --apks "$work/app.apks" --adb "$(type -P adb)"
  unzip -qj "$work/app.apks" '*.apk' -d "$work/apks"
  [ "$(adb shell pm path $app | wc -l)" -gt 1 ] || fail "the app was installed in one package"
  ! grep -q ' lib/' <<<"$(unzip -l "$work"/apks/base-master*.apk)" || fail "the main package has the native parts, so nothing was split"
  [ "$(unzip -l "$package" | grep -oE 'base/lib/[^/]+' | sort -u | xargs)" = 'base/lib/arm64-v8a base/lib/x86_64' ] || fail "the bundle has parts for other processors than the two the app is built for"
  # What was put in goes from this copy, and the bundle's own comes back
  zip -qd "$work/apks/base-master.apk" assets/reader/app/reader_start_app.pyc
  mkdir -p "$work/own/assets/reader/app"
  unzip -p "$package" base/assets/reader/app/reader_start.pyc > "$work/own/assets/reader/app/reader_start.pyc"
  (cd "$work/own" && zip -q0X "$work/apks/base-master.apk" assets/reader/app/reader_start.pyc)
  bash scripts/check_apk.sh "$work/apks/base-master.apk" --main-part || fail "the main package isn't as it should be"
  python3 -I scripts/pack_reader.py --check "$work"/apks/*.apk || fail "the reader's Python isn't as it should be in the packages"
else
  with_hello "$work/app.apk" assets
  "$tools/zipalign" -f -P 16 4 "$work/app.apk" "$work/aligned.apk"
  mv "$work/aligned.apk" "$work/app.apk"
  "$tools/apksigner" sign --ks "$key" --ks-pass pass:android "$work/app.apk"
  limit=300 adb install "$work/app.apk"
fi
limit=300 adb install "$work/check.apk"

in_zone America/St_Johns   # half an hour off the full ones, so neither UTC nor where the phone was

# Records for the reader to be kept from
tap_icon
until_so 120 "the welcome" says "Welcome to Sanguity" "Who are these records for?"
until_so 30 "the name's field" tap 'class="android.widget.EditText"'
adb shell input text Ben
until_so 30 "the name in the field" says Ben
until_so 30 "the Start button" tap '"Start"'
until_so 90 "the profile" says "There are no records here yet" Ben

# The check asks for its reader to be killed: the app itself can't
kill_when_asked() {
  local pid
  until pid=$(grep -oE 'reader check: kill [0-9]+' "$log" | tail -1 | tr -dc 0-9) && [ -n "$pid" ]; do sleep 0.2; done
  adb shell su 0 kill -9 "$pid"
}
kill_when_asked & killing=$!
limit=600 adb shell am instrument -w $app.check/.ReaderCheck | tr -d '\r' | tee "$said" || fail "the check didn't end"
kill "$killing" 2>/dev/null || true
for test in hello time_zone more_of_the_engine wall sealed lives_on broken own_place few_processes a_new_one_each_time overlapping stopped killed a_file_is_added eyes the_engine_reads_a_document second_job_refused ends_by_itself; do
  grep -q "^ok test_$test" "$said" || fail "test_$test"
done
! grep -q '^FAIL' "$said" || fail "see the lines above"
{ echo; echo "The reader, Android $(adb shell getprop ro.build.version.release | tr -d '\r'), .$kind:"; echo
  sed -n 's/^ok test_/- /p' "$said"; } >> "$summary"
adb shell ps -A | grep -F "$app:reader" && fail "a reader is still there"
# Each picture that was opened, by whose process it was: the phone's log has its number
opened=$(grep 'sanguity *: A picture is opened' "$log" | awk '{print $2}' | sort | uniq -c) || fail "no picture was opened, by the phone's log"
mine=$(sed -n "s/.*the app's own process: //p" "$said")
[ -n "$mine" ] || fail "the check didn't say which process the app's own was"
! awk '{print $2}' <<<"$opened" | grep -qx "$mine" || fail "the app itself opened a picture"
echo "Pictures were opened in $(wc -l <<<"$opened") processes, none of them the app's own" | tee -a "$summary"
# What the reader's seal (cpp/seal.c) refused to Android's own code and the engine's, in the readers that were watched: system calls
# by their numbers, 41 a socket and 310 a look into a process. Android 9's Linux can't say
refused=$(sed -nE 's/.* type=1326 .* syscall=([0-9]+) .*/\1/p' "$log" | sort -n | uniq -c | awk '{print "- call " $2 ", " $1 " times"}')
{ echo; echo "Refused by the reader's seal, and lived with:"; echo "${refused:-- nothing that the log has}"; } | tee -a "$summary"
no_crash
# a_file_is_added's and the papers' (testdata/papers/): the released app read them, and the app and its reader both ran
lacks "$log" -iE 'ada test|hemoglobin|labs\.csv|hematocrit|ferritin|example laboratory|page is turned|the second page' || fail "the phone's log has something of a person's file"
adb uninstall $app.check >/dev/null
rm -rf "$work"
echo OK
