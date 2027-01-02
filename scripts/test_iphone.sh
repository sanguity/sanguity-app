#!/usr/bin/env bash
# Runs the app on the newest simulated iPhone. Any copy of the app on it goes first, with its records, and so does everything in
# the phone's keychain.
# Usage, on a Mac: bash scripts/test_iphone.sh [app|screens|moments]     (after `flutter build ios --simulator --debug`)
# Only that part, or with none all three, one after the other. GitHub gives each a Mac of its own:
#   app      what's the phone's own, files that are added, a backup brought back, and the app itself, opened, locked and sent files
#   screens  what a person does on each screen, and all three ways in together
#   moments  the app ended at bad moments, and the phone full
# Leaves the app's log and a picture of each opening in out/, and the figures in $GITHUB_STEP_SUMMARY.
set -euo pipefail
cd "$(dirname "$0")/.."
only=${1:-}
case $only in ''|app|screens|moments) ;; *) echo "Usage: $0 [app|screens|moments]" >&2; exit 2 ;; esac
part() { [ -z "$only" ] || [ "$only" = "$1" ]; }
app=com.sanguity.app
out=out; log=$out/iphone-log.txt
summary=${GITHUB_STEP_SUMMARY:-/dev/null}
mkdir -p $out
phone=
private=   # set while the screen may show the backup's password: no picture is taken then
# The parts of that password, as a pattern
secret=$(sed -nE "s/^const password = '([a-z0-9]+)';$/\1/p" integration_test/around.dart | sed -E 's/[0-9]+/|/g')

fail() {
  echo "FAIL: $*" >&2
  [ -z "$phone" ] || [ -n "$private" ] || xcrun simctl io "$phone" screenshot $out/failed.png || true
  echo "What went wrong in the app, by its own words (lib/log.dart, python/phone_host/):" >&2
  what_broke | without_secret >&2 || true
  echo "The app's last lines in the log:" >&2
  tail -40 "$log" | without_secret >&2 || true
  exit 1
}
# The kinds of errors and the lines of code they went through. Apart from the rest, as the iPhone itself writes far more than
# the app. What Python writes to stderr is there, as dart_bridge's errors. The one warning is there at every opening. During a
# test Flutter has the app's own prints, so those are in what it said
what_broke() {
  LC_ALL=C grep -ahsE ' E  Runner\[.*\(dart_bridge\) |sanguity: ' "$log" "$out"/*_test*.txt \
    | grep -avE 'sanguity: ready|WARNING py\.warnings' | tail -40
}
# (By bytes, as every search here: a Mac's sed and grep can give up on some that are no text)
without_secret() { LC_ALL=C perl -pe "s/(?:$secret)/(the password)/gi"; }
# until_so <seconds> <what for> <command...>: waits until the command succeeds
until_so() {
  local end=$((SECONDS + $1)) seconds=$1 what=$2; shift 2
  until "$@"; do
    [ $SECONDS -lt $end ] || fail "waited $seconds s for $what"
    sleep 0.5
  done
}
# within <seconds> <command...>: a Mac has no timeout command
within() { perl -e 'alarm shift; exec @ARGV or exit 127' "$@"; }
# Every xcrun command has a limit: $limit, or 180 s
xcrun() {
  local status=0
  within "${limit:-180}" xcrun "$@" || status=$?
  [ $status != 142 ] || echo "FAIL: waited ${limit:-180} s for: xcrun $*" >&2   # 142: stopped by perl's alarm
  return $status
}

# search <limit in s> <grep's options, pattern and files...>: grep's own answer. Only 1 says that it isn't there; more than
# that is a file that couldn't be read, or 142, the limit
search() { local limit=$1; shift; within "$limit" env LC_ALL=C grep -a "$@"; }
# drop <pattern>: deletes what out/ has with it, or what can't be searched for it, as out/ goes to GitHub. False if there was any
drop() {
  local said status bad=
  for said in "$out"/*.txt; do
    [ -e "$said" ] || continue
    status=0; search 120 -qiE "$1" "$said" || status=$?
    case $status in
      1) continue ;;
      0) echo "$said had the password, a name or a search. It was deleted" ;;
      *) echo "$said couldn't be searched for the password. It was deleted" ;;
    esac
    rm -f "$said"; bad=yes
  done
  [ -z "$bad" ]
}

readies() { grep -c 'sanguity: ready' "$log" || true; }
more_readies_than() { [ "$(readies)" -gt "$1" ]; }

# The test's build takes the place of this one, which is put back at the end, for the next run
built=$(mktemp -d)/Runner.app
cp -R build/ios/iphonesimulator/Runner.app "$built"

[[ "$secret" =~ ^[a-z]+(\|[a-z]+)+$ ]] || fail "the backup's password isn't where it's looked for"

phone=$(xcrun simctl list devices available -j | python3 -c "
import json, re, sys
phones = [([int(n) for n in re.findall(r'\d+', runtime.split('.')[-1])], i, d['udid'], d['name'])
          for runtime, devices in json.load(sys.stdin)['devices'].items() if '.iOS-' in runtime
          for i, d in enumerate(devices) if d['name'].startswith('iPhone')]
ios, _, udid, name = max(phones)
print(name, 'with iOS', '.'.join(map(str, ios)), file=sys.stderr)
print(udid)")
on() { xcrun simctl list devices booted | grep "$phone" >/dev/null; }
on || xcrun simctl boot "$phone"
until_so 300 "the simulated iPhone to start" on
limit=300 xcrun simctl bootstatus "$phone" >/dev/null || fail "the simulated iPhone isn't ready"
xcrun simctl uninstall "$phone" $app || true   # with its records, from another run
follow_log() { (exec xcrun simctl spawn "$phone" log stream --style compact --predicate 'process == "Runner"') >> "$log" 2>&1 & logging=$!; }
: > "$log"
follow_log
carried=$(mktemp -d)   # the two backups. Not in out/, which anyone can get from GitHub
# However the script ends, unless it's killed outright, what it leaves was searched
ended() {
  local clean=0
  kill "$logging" 2>/dev/null || true
  for _ in {1..20}; do kill -0 "$logging" 2>/dev/null || break; sleep 0.5; done   # it may still write
  drop "$secret" >&2 || clean=1   # first: the rest can fail
  [ ! -d "$carried/disk" ] || hdiutil detach -quiet -force "$carried/disk" 2>/dev/null || true
  rm -rf "$carried" build/ios/iphonesimulator/Runner.app || true
  cp -R "$built" build/ios/iphonesimulator/ || true
  [ $clean = 0 ] || exit 1
}
trap ended EXIT
until_so 180 "the simulated iPhone's log" test -s "$log"

# shellcheck source=scripts/env.sh
source scripts/env.sh
# begun <what flutter said>: a test has begun ("00:05 +2: its name"), not only been loaded
begun() { [ -n "$(grep -E '^[0-9:]+ \+[0-9]+.*: ' "$1" | grep -v ': loading ')" ]; }
# pictures_of <what flutter says>: a picture of the screen each time the test asks for one there, until it's killed
pictures_of() {
  local name taken=" "
  while sleep 1; do
    for name in $(sed -nE 's/^.*Picture: ([a-z-]+).*$/\1/p' "$1"); do
      [[ $taken != *" $name "* ]] || continue
      taken+="$name "
      xcrun simctl io "$phone" screenshot "$out/$name.png" >/dev/null 2>&1 || true
    done
  done
}
# in_the_app <test> <flutter's options...>: one test in integration_test/, in a build of its own. The app and its data stay.
# What flutter says goes to out/, under the test's name or $called.
# Flutter finds the opened test by one line of the phone's log. On a slow Mac it can start reading after that line, and
# then waits for good. So a test that hasn't begun 4 minutes after its build is started again, twice at most; one that has
# begun never is
in_the_app() {
  local test=$1 said=$out/${called:-$1}.txt try run shown taking built_at status; shift
  for try in 1 2 3; do
    echo "== integration_test/$test.dart $*"
    : > "$said"
    tail -f "$said" & shown=$!
    pictures_of "$said" & taking=$!
    # (within, but not as a function: kill would stop that and leave flutter)
    perl -e 'alarm shift; exec @ARGV or exit 127' 1200 \
      flutter test "integration_test/$test.dart" --reporter expanded -d "$phone" --no-uninstall "$@" > "$said" & run=$!
    built_at=
    while kill -0 $run 2>/dev/null && ! begun "$said"; do
      if [ -z "$built_at" ]; then
        ! grep -q 'Xcode build done' "$said" || built_at=$SECONDS
      elif [ $((SECONDS - built_at)) -ge "${begins_in:-240}" ]; then
        kill $run
        break
      fi
      sleep 1
    done
    status=0; wait $run || status=$?
    sleep 1; kill $shown $taking; wait $shown $taking 2>/dev/null || true
    [ $status != 0 ] || break
    if begun "$said" || [ -z "$built_at" ] || [ $try = 3 ]; then
      fail "integration_test/$test.dart failed, never began, or took over 20 minutes"
    fi
    echo "It never began, so it's started again"
    xcrun simctl terminate "$phone" $app || true
  done
  grep -q 'All tests passed!' "$said" || fail "integration_test/$test.dart didn't run"
}
# The app of integration_test/moments.dart takes the place of the other one. The records are on a small disk of their own, in the
# place of their folder: that can be filled, and the Mac's own can't
bad_moments() {
  echo "== The app ended at bad moments, and the phone full"
  # shellcheck source=scripts/moments.sh
  source scripts/moments.sh
  flutter build ios --simulator --debug -t integration_test/moments.dart \
    --dart-define=SAMPLES="$PWD/build/samples" --dart-define=PAGE="$PWD/testdata/page.jpg"
  xcrun simctl uninstall "$phone" $app
  xcrun simctl keychain "$phone" reset
  xcrun simctl install "$phone" build/ios/iphonesimulator/Runner.app
  disk=$carried/disk
  moments_at="$(xcrun simctl get_app_container "$phone" $app data)/Library/Application Support"
  hdiutil create -quiet -size 700m -fs APFS -volname moments "$carried/disk.dmg"
  mkdir "$disk"
  hdiutil attach -quiet -nobrowse -mountpoint "$disk" "$carried/disk.dmg"
  moments_folder() { mkdir -p "$disk/sanguity" "$moments_at/moments/next"; ln -s "$disk/sanguity" "$moments_at/sanguity"; }
  moments_next() { echo "$2" > "$moments_at/moments/next/$1"; }
  moments_open() {
    xcrun simctl terminate "$phone" $app 2>/dev/null || true
    moment_pid=$(xcrun simctl launch "$phone" $app | awk '{print $2}')
    [ -n "$moment_pid" ] || fail "the app wasn't opened"
  }
  moments_gone() { ! kill -0 "$moment_pid" 2>/dev/null; }
  moments_said() { LC_ALL=C grep -a 'flutter: ' "$log"; }
  moments_reader() {
    moments_go_on
    until_so 60 "the file to be taken in" test -e "$moments_at/moments/reading"
    sleep 0.5
    rm "$moments_at/moments/reading"
    echo "The reader is a thread of the app on an iPhone, so nobody can see from outside how far it is after half a second"
  }
  moments_go_on() { rm "$moments_at/moments/hold"; }
  # What the disk says is left isn't what can be written: a Mac's keeps some MB that nobody gets. So the room is put aside first,
  # the rest is written until nothing more goes, and then the room is given back
  taken() { ! dd if=/dev/zero of="$disk/filler-$1" bs="$2" ${3:+count="$3"} 2>/dev/null; }   # whether it ended for want of room
  moments_room() {
    local want=$1 went
    if [ "$want" = all ] && ls "$disk"/filler* >/dev/null 2>&1; then
      echo "Room left until now: $(df -k "$disk" | awk 'END {print $4}') KB by the disk's word"
    fi
    rm -f "$disk"/filler*
    if [ "$want" = all ]; then return; fi
    # A Mac may free some of its own only once the disk is full, so more is left than was put aside: it's then filled anew
    local go; for go in 1 2 3 4 5; do
      dd if=/dev/zero of="$disk/filler-room" bs=1048576 count="$want" 2>/dev/null || fail "there aren't even $want MB of room"
      sync
      taken most 1048576 || fail "the disk won't be filled"
      taken rest 4096 || fail "the disk won't be filled to its end"
      rm "$disk/filler-room"
      sync
      ! taken more 1048576 $((want + 2)) || break
      [ $go -lt 5 ] || fail "more than $want MB of room are left"
      echo "More than $want MB of room were left: filled anew"
      rm -f "$disk"/filler*
      sync
      sleep 3
    done
    went=0   # (with no room at all not even that file is there)
    if [ -e "$disk/filler-more" ]; then went=$(($(wc -c < "$disk/filler-more") / 1024)); fi
    rm -f "$disk/filler-more"
    sync
    echo "Room left: $went KB could be written, of $(df -k "$disk" | awk 'END {print $4}') KB by the disk's word"
  }
  all_moments
  xcrun simctl terminate "$phone" $app 2>/dev/null || true
  hdiutil detach -quiet -force "$disk" || true
}
[ -f build/samples/expected.json ] || fail "the files to add aren't there: run scripts/samples.py first"
stopped_and_again() {   # <test> <flutter's options...>: once on a phone without the app, and after the app was stopped
  local test=$1; shift
  xcrun simctl uninstall "$phone" $app
  xcrun simctl keychain "$phone" reset
  in_the_app "$test" "$@"
  xcrun simctl terminate "$phone" $app 2>/dev/null || true
  called=$test-again in_the_app "$test" --dart-define=OPENED_AGAIN=true "$@"
}

if part app; then
  xcrun simctl keychain "$phone" reset   # a key outlives the app, so one from another run may be there
  in_the_app phone_test --dart-define=REPOSITORY="$PWD"   # where a simulated iPhone's app finds the papers it's to read
  { echo; echo "Pictures and words, iPhone:"; echo; sed -n 's/^.*papers: /- /p' $out/phone_test.txt; } | tee -a "$summary"
  records="$(xcrun simctl get_app_container "$phone" $app data)/Library/Application Support/sanguity"
  xattr "$records" | tee $out/marks.txt
  grep -q com_apple_backup_excludeItem $out/marks.txt || fail "the records' folder isn't kept out of backups"
  xcrun simctl uninstall "$phone" $app
  in_the_app phone_test --dart-define=INSTALLED_AGAIN=true
  xcrun simctl uninstall "$phone" $app
  in_the_app add_test --dart-define=SAMPLES="$PWD/build/samples"   # a simulated iPhone reads the Mac's own files
  { echo; echo "Files added, iPhone:"; echo; grep -oE 'Added: .*' $out/add_test.txt | sed 's/^Added: /- /'; echo; } | tee -a "$summary"
  xcrun simctl uninstall "$phone" $app
  xcrun simctl keychain "$phone" reset
  in_the_app first_opening_test
  echo "== A file added, and undone once the app was stopped and opened again"
  stopped_and_again adding_test
fi

if part screens; then
  echo "== A record renamed, and the app stopped and opened again"
  stopped_and_again timeline_test
  echo "== Labs, and a lab's chart"
  xcrun simctl uninstall "$phone" $app
  xcrun simctl keychain "$phone" reset
  in_the_app labs_test
  echo "== Today, and a dose ticked there"
  xcrun simctl uninstall "$phone" $app
  xcrun simctl keychain "$phone" reset
  in_the_app overview_test
  echo "== A document found and opened, and a copy of it saved"
  xcrun simctl uninstall "$phone" $app
  xcrun simctl keychain "$phone" reset
  in_the_app documents_test
  echo "== A page scanned, shown under Papers, and found by a word on it"
  xcrun simctl uninstall "$phone" $app
  xcrun simctl keychain "$phone" reset
  in_the_app scan_test --dart-define=PAGE="$PWD/testdata/page.jpg"   # a simulated iPhone reads the Mac's own files
  echo "== What's behind a person's initial: another unit, an Undo, an export, and somebody added and removed"
  xcrun simctl uninstall "$phone" $app
  xcrun simctl keychain "$phone" reset
  in_the_app more_test
  echo "== A dose logged, and the app stopped and opened again"
  stopped_and_again medications_test
  echo "== A result and a medication typed in, and the app stopped in the middle of another and opened again"
  stopped_and_again type_in_test
  echo "== Results typed in, a page scanned and a whole export added; stopped and opened again, searched, and the export undone"
  stopped_and_again together_test --dart-define=SAMPLES="$PWD/build/samples" --dart-define=PAGE="$PWD/testdata/page.jpg"
fi

if part moments; then bad_moments; fi

# kept_in <what> <folder>: fails if the password can be read in a file there, or if one couldn't be searched. False if the
# folder isn't there, or has no file of SQLite's, so that nothing was searched. A file may go away meanwhile, so an error is
# tried again
kept_in() {
  local what=$1 folder=$2 try status has
  [ -d "$folder" ] || return 1
  for try in 1 2 3; do
    status=0; has=$(search 120 -rlF -D skip 'SQLite format 3' "$folder" 2>&1) || status=$?
    [ $status != 1 ] || return 1
    if [ $status = 0 ]; then
      has=$(search 120 -rliE -D skip "$secret" "$folder" 2>&1) || status=$?
      [ $status != 0 ] || fail "the password can be read in $what: $has"
      [ $status != 1 ] || { echo "The password can't be read in $what"; return 0; }
    fi
    echo "Try $try to search $what ended with $status: $has"
    sleep 2
  done
  fail "$what couldn't be searched for the password"
}
search_kept() {
  xcrun simctl terminate "$phone" $app 2>/dev/null || true   # so that its files stand still
  kept_in "the app's files" "$(xcrun simctl get_app_container "$phone" $app data)" || fail "the app's files weren't found"
  # Where they are is Xcode's own affair, so it's only said if they aren't there
  kept_in "the keychain's files" "$HOME/Library/Developer/CoreSimulator/Devices/$phone/data/Library/Keychains" \
    || echo "The simulated iPhone's keychain has no files where they were looked for, so nobody searched them" | tee -a "$summary"
}

if part app; then
  echo "== A backup, and the app removed and installed again"
  documents() { echo "$(xcrun simctl get_app_container "$phone" $app data)/Documents"; }
  xcrun simctl uninstall "$phone" $app
  xcrun simctl keychain "$phone" reset
  private=yes
  # A simulated iPhone has the Mac's time zone. GitHub's Macs are given two, between which it's always another day, so one of
  # them is also another than UTC's; the second comes while the app is open, once the test asks for it. A Mac of your own keeps
  # its zone, and nothing changes
  if [ -n "${CI:-}" ]; then
    macs_zone=$(readlink /etc/localtime)
    zone() { sudo ln -sf "$1" /etc/localtime; }
    zone /var/db/timezone/zoneinfo/Pacific/Midway
    : > $out/backup_make_test.txt
    (until grep -q 'Now another time zone' $out/backup_make_test.txt; do sleep 1; done
     zone /var/db/timezone/zoneinfo/Pacific/Kiritimati) & changing=$!
    in_the_app backup_make_test --dart-define=AHEAD=-660 --dart-define=AHEAD_THEN=840
    wait $changing
    zone "$macs_zone"
  else
    in_the_app backup_make_test --dart-define=AHEAD="$(date +%z | awk '{m = substr($0, 2, 2) * 60 + substr($0, 4, 2); print (/^-/ ? -m : m)}')"
  fi
  from=$(documents)
  cp "$from/open.sanguity" "$from/locked.sanguity" "$carried/"
  for file in open locked; do
    [ "$(tail -c 8 "$carried/$file.sanguity")" = SGPHONE2 ] || fail "$file.sanguity isn't a whole backup"
  done
  search_kept   # the records and one of the backups have it now, sealed
  xcrun simctl uninstall "$phone" $app
  xcrun simctl install "$phone" "$built"
  to=$(documents)
  [ ! -e "$to/open.sanguity" ] || fail "the app's folder wasn't removed with it"
  mkdir -p "$to"
  cp "$carried"/*.sanguity "$to/"
  in_the_app backup_restore_test
  xcrun simctl keychain "$phone" reset   # the records stay, and nothing on the phone opens them
  called=backup_restore_test-records-there in_the_app backup_restore_test --dart-define=RECORDS_THERE=true
  private=
  rm "$(documents)"/*.sanguity
  search_kept

  echo "== The app itself, with the records that were brought back"
  xcrun simctl install "$phone" "$built"
  opened=$(readies)
  { echo; echo "| Opening | Seconds to ready |"; echo "|---|---|"; } >> "$summary"
  for what in "with the records brought back" "after the app was stopped"; do
    since=$(python3 -c 'import datetime; print(datetime.datetime.now())')
    xcrun simctl launch "$phone" $app
    until_so 90 "\"sanguity: ready\" ($what)" more_readies_than "$opened"
    opened=$((opened + 1))
    at=$(grep 'sanguity: ready' "$log" | sed -n "${opened}p" | cut -c1-23)
    seconds=$(python3 -c "import datetime as d, sys; a, b = map(d.datetime.fromisoformat, sys.argv[1:]); print(round((b - a).total_seconds(), 1))" "$since" "$at")
    echo "| iPhone: $what | $seconds |" | tee -a "$summary"
    sleep 3   # for the names to be on the screen
    xcrun simctl io "$phone" screenshot "$out/iphone-$opened.png"
    if [ "$what" = "with the records brought back" ]; then   # behind another app and back: the cover must come off
      xcrun simctl launch "$phone" com.apple.Preferences
      sleep 3
      xcrun simctl launch "$phone" $app
      sleep 3
      xcrun simctl io "$phone" screenshot "$out/iphone-back.png"
    fi
    xcrun simctl terminate "$phone" $app
  done

  echo "== With a face"
  # with_a_face: the phone is given one, and the app leave to use it, which iOS asks for only once. Then the app is opened, and
  # the face held in front of it. What comes of it is only in the pictures. (bash doesn't stop at an error in a function that
  # has || behind it, so each command says so itself)
  with_a_face() {
    local allowed="$HOME/Library/Developer/CoreSimulator/Devices/$phone/data/Library/TCC/TCC.db"
    kill $logging 2>/dev/null || true
    xcrun simctl shutdown "$phone" && sqlite3 "$allowed" "REPLACE INTO access (service, client, client_type, auth_value, \
      auth_reason, auth_version, flags) VALUES ('kTCCServiceFaceID', '$app', 0, 2, 2, 1, 0)" || return 1
    xcrun simctl boot "$phone" && limit=300 xcrun simctl bootstatus "$phone" >/dev/null || return 1
    follow_log || return 1
    xcrun simctl spawn "$phone" notifyutil -s com.apple.BiometricKit.enrollmentChanged 1 || return 1
    xcrun simctl spawn "$phone" notifyutil -p com.apple.BiometricKit.enrollmentChanged || return 1
    sleep 5
    xcrun simctl launch "$phone" $app || return 1
    sleep 15
    xcrun simctl io "$phone" screenshot $out/iphone-face-asked.png || return 1
    xcrun simctl spawn "$phone" notifyutil -p com.apple.BiometricKit_Sim.pearl.match || return 1
    sleep 5
    xcrun simctl io "$phone" screenshot $out/iphone-face-seen.png || return 1
  }
  with_a_face || fail "the simulated iPhone couldn't be given a face"

  echo "== A hospital's answer from outside: the iPhone knows no app that takes one"
  xcrun simctl openurl "$phone" 'https://hospital.example/' || fail "the simulated iPhone opens no address at all, so nothing can be said of this one"
  ! xcrun simctl openurl "$phone" 'com.sanguity.app://connected?code=x' || fail "an app took a hospital's answer from outside"

  echo "== A file from another app, while the app is closed and locked"
  sent=$carried/Quorvelin-labs.json
  echo '{"resourceType": "Bundle", "type": "collection"}' > "$sent"
  tmp="$(xcrun simctl get_app_container "$phone" $app data)/Library/Application Support/sanguity/tmp"
  # The first file of each lot that was copied. The app holds a lot until the question whose it is has its answer
  lots() { find "$tmp" -path '*/adding*/0' ! -path '*.part/*' 2>/dev/null; }
  copied() { [ -n "$(lots)" ]; }
  face() { xcrun simctl spawn "$phone" notifyutil -p com.apple.BiometricKit_Sim.pearl.match; }
  still_locked() { sleep 15; ! copied || fail "the file was copied while the app was locked"; }
  xcrun simctl terminate "$phone" $app || true
  ! copied || fail "there's a file before any was sent"
  xcrun simctl openurl "$phone" "file://$sent" || fail "the simulated iPhone doesn't open files"
  still_locked
  xcrun simctl io "$phone" screenshot $out/iphone-sent-locked.png
  face
  until_so 60 "the file to be copied" copied
  cmp "$sent" "$(lots)" || fail "the copy isn't the file"
  xcrun simctl io "$phone" screenshot $out/iphone-sent-open.png
  xcrun simctl terminate "$phone" $app

  # Sent again, and the app ended before anybody unlocked it: the file waits for the next start, and only for that one
  xcrun simctl openurl "$phone" "file://$sent"
  still_locked
  xcrun simctl terminate "$phone" $app
  xcrun simctl launch "$phone" $app
  still_locked
  face
  until_so 60 "the file to be copied, after the app was ended" copied
  cmp "$sent" "$(lots)" || fail "the copy isn't the file, after the app was ended"
  xcrun simctl terminate "$phone" $app
  xcrun simctl launch "$phone" $app
  still_locked
  face
  sleep 15
  ! copied || fail "the file was offered a second time"
  xcrun simctl terminate "$phone" $app
fi

# Two photos as an app sent them in an earlier run, both named .heic (SentFiles in ios/Runner/PhoneAdding.swift): one is what its
# name says, and is a JPEG by the time anybody is asked about it; the other is a TIFF, which stays as it came
mkdir -p "$tmp/sent/000000000000001-photos"
cp testdata/papers/small.heic "$tmp/sent/000000000000001-photos/0"
cp testdata/papers/small.tif "$tmp/sent/000000000000001-photos/1"
echo '["Quorvelin.heic", "Quorvelin-scan.heic"]' > "$tmp/sent/000000000000001-photos/names.json"
xcrun simctl launch "$phone" $app
still_locked
face
until_so 60 "the photos to be copied" copied
photo=$(lots)
sips -g format -g pixelWidth -g pixelHeight "$photo" | tee $out/photo.txt
for one in 'format: jpeg' 'pixelWidth: 120' 'pixelHeight: 80'; do
  grep -q "$one" $out/photo.txt || fail "the HEIC photo didn't become a JPEG of its size"
done
cmp testdata/papers/small.tif "$(dirname "$photo")/1" || fail "a TIFF named .heic was opened as a photo"
xcrun simctl io "$phone" screenshot $out/iphone-sent-photos.png
xcrun simctl terminate "$phone" $app

echo "== The password and the names, in what's kept of this run"
# What flutter said during each test has the app's own prints; the phone's log has them where the app ran by itself, and what
# Python says always: its versions, as it starts
own=()
if part app; then own+=("$log" "$out"/{first_opening_test,adding_test{,-again},backup_make_test,backup_restore_test{,-records-there}}.txt); fi
if part screens; then own+=("$out"/{{labs,overview,documents,scan,more}_test,{timeline,medications,type_in,together}_test{,-again}}.txt); fi
for said in ${own[@]+"${own[@]}"}; do   # (a Mac's bash takes an empty list for one that was never set)
  grep -q 'sanguity: ready' "$said" || fail "$said doesn't have the app's own lines, so looking in it shows nothing"
done
versions=$(grep -oE 'Python 3\.[0-9.]+, SQLite .*' "$log" | tail -1) || fail "the engine's versions aren't in the log"
drop "$secret|zoë|ada test|avery|quorvane|fictionamide|hemoglobin|chest x-ray|metformin|lisinopril|iron tablets|quorvelin|colleague|biopsy|requisition|abdomen" \
  || fail "the password, a name, a search or a file's name was logged, or it can't be told"

shopt -s nullglob   # the moments have no tests
tests=("$out"/*_test*.txt)
shopt -u nullglob
logs=("$log" ${tests[@]+"${tests[@]}"})
if [ "$only" = moments ]; then
  # A phone that takes over 5 seconds to say its zone has the app open without it (lib/phone/phone.dart), as some of these many
  # openings do on a slow Mac. So here it's enough that Python knew it at one
  openings=$(LC_ALL=C grep -acE 'Python 3\.[0-9.]+, SQLite ' "$log")
  unknown=$(LC_ALL=C grep -ac "time zone isn't known" "$log" || [ $? = 1 ]) || fail "$log couldn't be searched for the time zone"
  echo "The phone's time zone wasn't known in time at $unknown of $openings openings" | tee -a "$summary"
  [ "$unknown" -lt "$openings" ] || fail "Python doesn't know the phone's time zone"
else
  for said in "${logs[@]}"; do
    status=0; search 120 -q "time zone isn't known" "$said" || status=$?
    [ $status = 1 ] || fail "Python doesn't know the phone's time zone, or $said couldn't be searched for that"
  done
fi

# (what's tried on purpose is in first_opening_test)
if part app; then logs=(--tried "${logs[@]}"); fi
python3 -I scripts/network_log.py "${logs[@]}" || fail "the app needs the network, which it doesn't get: see the line above"

{ echo; echo "$versions"; echo; } | tee -a "$summary"
if [ "$only" != moments ]; then
  echo "Nothing checks what the iPhone's pictures show: look at them (iphone-${only:-app}-run)." | tee -a "$summary"
fi
echo OK
