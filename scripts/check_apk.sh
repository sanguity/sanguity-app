#!/usr/bin/env bash
# Fails unless the app asks for exactly its three permissions, none of them the internet, doesn't look for apps
# to hand selected text to, and keeps its data out of Android's backups.
# Usage: bash scripts/check_apk.sh <apk>     (aapt2 comes from $AAPT2, the PATH or the newest Android build tools)
set -euo pipefail
apk=${1:?Usage: $0 <apk>}
# The phone's own lock, by its new name and its old one: Android asks the person nothing for these. The last AndroidX
# adds; only the app itself can use it
allowed=$(sort <<'NAMES'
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

manifest=$("$aapt2" dump xmltree --file AndroidManifest.xml "$apk")
[[ $manifest != *PROCESS_TEXT* ]] || { echo "  FAIL: other apps can offer themselves for selected text (PROCESS_TEXT)"; bad=1; }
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
[ $bad = 0 ] && echo "  OK"
exit $bad
