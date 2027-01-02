#!/usr/bin/env bash
# Fails unless the app asks for exactly its seven permissions, none of them the microphone or the place, doesn't look for apps
# to hand selected text to, lets other apps reach only its screen, what takes the files they send, and where a hospital's page for
# signing in leads back to, keeps its data out of Android's backups, and has the reader for a person's files: walled off, with its Python, and without the check that runs
# inside the app or its jobs (scripts/reader_check/); that nothing of Google's is in it; and that what reads pictures and words is
# there, and is no larger than it may be. And unless its list of licences has all that's in it, it's made for
# Android 16 or later, as Google Play asks, and what's inside is as scripts/check_inside.py says: libraries for memory pages of
# 16 KB, no address of another machine, no test, no record, and no more megabytes than scripts/app_sizes.txt allows.
# Usage: bash scripts/check_apk.sh <apk> [--main-part]     (--main-part: of the parts a bundle comes to a phone in, the one
# without the libraries. It needs python3; aapt2 comes from $AAPT2, the PATH or the newest Android build tools)
set -euo pipefail
apk=${1:?Usage: $0 <apk> [--main-part]}
[[ ${2:-} =~ ^(--main-part)?$ && $# -le 2 ]] || { echo "Usage: $0 <apk> [--main-part]" >&2; exit 2; }
# The internet, for the hospitals a person connects to (lib/hospital/). The phone's own lock, by its new name and its old one, and word of a restart, to set the reminders again: Android asks the
# person nothing for these. It asks them for the notifications, and for the
# camera once they scan a page. The last AndroidX adds; only the app itself can use it
allowed=$(sort <<'NAMES'
android.permission.CAMERA
android.permission.INTERNET
android.permission.POST_NOTIFICATIONS
android.permission.RECEIVE_BOOT_COMPLETED
android.permission.USE_BIOMETRIC
android.permission.USE_FINGERPRINT
com.sanguity.app.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION
NAMES
)

aapt2=${AAPT2:-$(command -v aapt2 || true)}
if [ -z "$aapt2" ] && [ -n "${ANDROID_HOME:-}" ]; then
  aapt2=$(find "$ANDROID_HOME/build-tools" -name aapt2 | sort -V | tail -1)
fi
[ -n "$aapt2" ] || { echo "aapt2 not found: set AAPT2 or ANDROID_HOME" >&2; exit 2; }

echo "$apk"
bad=0
# Every line but the package's name is a permission asked for or defined: uses-permission, uses-permission-sdk-23, ...
permissions=$("$aapt2" dump permissions "$apk")
permissions=$(sed -e '/^package: /d' -e '/^$/d' <<<"$permissions")
echo "  Permissions:"; sed 's/^/    /' <<<"${permissions:-none}"
names=$(sed -E "s/^[^:]*: *//; s/^name='([^']*)'.*/\1/" <<<"$permissions" | sort -u)
if [ "$names" != "$allowed" ]; then
  echo "  FAIL: the permissions must be exactly:"; sed 's/^/    /' <<<"$allowed"; bad=1
fi

target=$("$aapt2" dump badging "$apk" | sed -nE "s/^targetSdkVersion:'(.*)'$/\1/p")
echo "  Made for Android's API: ${target:-not said}"
[[ $target =~ ^[0-9]+$ && $target -ge 36 ]] || { echo "  FAIL: targetSdkVersion must be 36 or more, or Google Play takes no new app"; bad=1; }
manifest=$("$aapt2" dump xmltree --file AndroidManifest.xml "$apk")
[[ $manifest != *PROCESS_TEXT* ]] || { echo "  FAIL: other apps can offer themselves for selected text (PROCESS_TEXT)"; bad=1; }
# What other apps can start or call. AndroidX's receiver only answers to who has Android's own DUMP, as adb does
exported=$(awk '
  function said() { if (open) print name (leave == "" ? "" : " (" leave ")"); open = 0; name = leave = "" }
  / E: / { said(); part = $0 ~ / E: (activity|activity-alias|receiver|service|provider) /; at = match($0, /E:/) }
  part && match($0, /A:/) == at + 2 {
    value = $0; sub(/^[^=]*="?/, "", value); sub(/".*/, "", value)
    if ($0 ~ /:name\(/) name = value
    if ($0 ~ /:permission\(/) leave = value
    if ($0 ~ /:exported\(.*=(true|\(type 0x12\)0xffffffff)/) open = 1
  }
  END { said() }' <<<"$manifest" | sort | xargs)
echo "  Open to other apps: ${exported:-nothing}"
if [ "$exported" != "androidx.profileinstaller.ProfileInstallReceiver (android.permission.DUMP) com.sanguity.app.ConnectedActivity com.sanguity.app.MainActivity com.sanguity.app.SentActivity" ]; then
  echo "  FAIL: only the app's screen, what takes the files that are sent, and where a hospital's page leads back to may be open to other apps"; bad=1
fi
# "content" is a file another app sends. An address by a name of the app's own could be taken by any other app, and a hospital's code with it
addresses=$(awk '/^ *E: /{ours = / E: data /} ours && /^ *A: /{sub(/^ *A: [^(]*:/, ""); sub(/ \(Raw: .*/, ""); if (!/^mimeType\(/) print}' <<<"$manifest" | sort | xargs -d '\n')
echo "  Opens addresses of: ${addresses:-nothing}"
verified=$(grep -cE ':autoVerify\(0x010104ee\)=(true|\(type 0x12\)0xffffffff)' <<<"$manifest" || true)
if [ "$addresses" != 'host(0x01010028)="sanguity.com" path(0x0101002a)="/app/connected" scheme(0x01010027)="content" scheme(0x01010027)="https"' ] || [ "$verified" != 1 ]; then
  echo "  FAIL: a hospital's page must lead back by https://sanguity.com/app/connected, which Android looks up, and by no other address"; bad=1
fi
# Else Flutter takes a page's address from whatever app opens this one
links=$(grep -A2 'flutter_deeplinking_enabled' <<<"$manifest" | grep -E ':value\(0x01010024\)=(false|\(type 0x12\)0x0)' || true)
[ -n "$links" ] || { echo "  FAIL: flutter_deeplinking_enabled must be false"; bad=1; }
backup=$(sed -n 's/^ *A: .*:\(allowBackup(.*\)/\1/p' <<<"$manifest")
echo "  Backup: ${backup:-allowBackup is not set (Android then allows it)}"
if ! [[ $backup =~ ^allowBackup\(0x01010280\)=(false|\(type\ 0x12\)0x0)$ ]]; then
  echo "  FAIL: allowBackup must be false"; bad=1
fi
rules=$(sed -n 's/^ *A: .*:\(dataExtractionRules(.*\)/\1/p' <<<"$manifest")
echo "  Move to a new phone: ${rules:-dataExtractionRules is not set (Android 12 and up then copies the data)}"
if ! [[ $rules =~ ^dataExtractionRules\(0x0101063e\)=@0x[0-9a-f]+$ ]]; then
  echo "  FAIL: dataExtractionRules must name the app's rules"; bad=1
else
  # What they say, all of it, on one line. The build renames the file, so its name comes from the number in the manifest
  file=$("$aapt2" dump resources "$apk" | sed -nE "/resource ${rules##*@} /,/ resource /s/.*\(file\) ([^ ]+) type=XML.*/\1/p")
  said=$("$aapt2" dump xmltree --file "$file" "$apk" | sed -nE 's/^ *E: ([^ ]+).*/\1/p; s/^ *A: ([a-z]+="[^"]*").*/\1/p' | xargs) || true
  want=data-extraction-rules
  for part in cloud-backup device-transfer; do
    want+=" $part"
    for domain in root file database sharedpref external device_{root,file,database,sharedpref}; do want+=" exclude domain=$domain path=."; done
  done
  if [ "$said" != "$want" ]; then
    echo "  FAIL: the rules must leave out every kind of data, but say: ${said:-nothing}"; bad=1
  fi
fi

# The reader's service: what the manifest says of it, up to the next element
service=$(awk '/^ *E: /{if (found) exit; one = ""} {one = one $0 "\n"} /:name\(0x01010003\)="com.sanguity.app.ReaderService"/{found = 1} END {if (found) printf "%s", one}' <<<"$manifest")
true_='(true|\(type 0x12\)0xffffffff)' false_='(false|\(type 0x12\)0x0)'
if [[ $service =~ :isolatedProcess\(0x[0-9a-f]+\)=$true_ && $service =~ :exported\(0x[0-9a-f]+\)=$false_ && $service =~ :process\( ]]; then
  echo "  The reader: walled off, in a process of its own"
else
  echo "  FAIL: ReaderService must be isolatedProcess, not exported, with a process of its own, but is: ${service:-not there}"; bad=1
fi
python3 -I "$(dirname "$0")/pack_reader.py" --check "$apk" || bad=1
python3 -I "$(dirname "$0")/licences.py" --check "$apk" || bad=1
python3 -I "$(dirname "$0")/check_inside.py" "$apk" ${2:+"$2"} || bad=1
if grep -qE '^ *E: instrumentation' <<<"$manifest" || [[ $manifest =~ :(debuggable|testOnly|shell)\(0x[0-9a-f]+\)=$true_ ]]; then
  echo "  FAIL: the manifest lets another program run inside the app, or look into it"; bad=1
fi
if [[ $manifest =~ :(allowSharedIsolatedProcess|useAppZygote)\(0x[0-9a-f]+\)=$true_ ]]; then
  echo "  FAIL: the manifest lets a walled-off process share something with another"; bad=1
fi
if python3 -I - "$apk" <<'PY'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as z:
    dex = any(b"com/sanguity/app/check/" in z.read(n) for n in z.namelist() if n.endswith(".dex"))
    sys.exit(not (dex or any("readercheck" in n for n in z.namelist())))   # its Python: pack_reader.py --check, above
PY
then
  echo "  FAIL: the check of the reader is in the app"; bad=1
fi
python3 -I - "$apk" "$(dirname "$0")/build_tesseract.sh" <<'PY' || bad=1
import hashlib, os, re, sys, zipfile, zlib
most = 12_000_000   # bytes of download, for what reads pictures and words
with zipfile.ZipFile(sys.argv[1]) as z:
    wrong = [f"{what} is in the app" for what in ("com.google.android.gms", "com.google.mlkit")
             if any(what.replace(".", "/").encode() in z.read(n) for n in z.namelist() if n.endswith(".dex"))]
    wrong += [f"{n} is in the app" for n in z.namelist() if re.search(r"(?i)mlkit|play-services", n)]
    ours = [n for n in z.namelist() if n.endswith("/libwords.so") or n == "assets/eng.traineddata"]
    with open(sys.argv[2], encoding="utf-8") as f:
        should = re.search(r"english=\(eng\.traineddata ([0-9a-f]{64})", f.read())[1]
    if "assets/eng.traineddata" not in ours or hashlib.sha256(z.read("assets/eng.traineddata")).hexdigest() != should:
        wrong.append("what Tesseract reads English by isn't in the app, or isn't the file it should be")
    whole = sum(z.getinfo(n).compress_size for n in ours)
    each = {n: len(zlib.compress(z.read(n))) for n in ours}   # a phone gets the library for its own processor only
    load = each.get("assets/eng.traineddata", 0) + max((s for n, s in each.items() if n.startswith("lib/")), default=0)
    size = os.path.getsize(sys.argv[1])
    print(f"  Size: {size / 1e6:.1f} MB, {(size - whole) / 1e6:.1f} MB without what reads the words in pictures, which adds {load / 1e6:.1f} MB to a download")
    if load > most:
        wrong.append(f"that's more than {most / 1e6:.0f} MB")
sys.exit("\n".join(f"  FAIL: {what}" for what in wrong) or 0)
PY
[ $bad = 0 ] && echo "  OK"
exit $bad
