#!/usr/bin/env bash
# Signs a release's files. The only thing that ever sees the key: it runs Android's and Java's own signing tools and nothing else,
# hands them the key and its password as files only it can read, and takes both away at the end, whatever happens.
# Usage: RELEASE_KEY=<the key's file, in base64> RELEASE_KEY_PASSWORD=<...> bash scripts/sign_release.sh <unsigned> <signed> <fingerprint file>
#   <unsigned> has the .apk and .aab files, <signed> is made. Needs ANDROID_HOME and Java.
set +x -euo pipefail
umask 077
key=${RELEASE_KEY:-} password=${RELEASE_KEY_PASSWORD:-}
unset RELEASE_KEY RELEASE_KEY_PASSWORD   # so that no program started here gets them
from=${1:?} to=${2:?} named=${3:?}

stop() { echo "STOP: $*" >&2; [ -z "${GITHUB_ACTIONS:-}" ] || echo "::error::$*"; exit 1; }
where='the GitHub environment "release" (docs/releasing.md says how)'
[ -n "$key" ] || stop "There's no key: put it as the secret RELEASE_KEY into $where."
[ -n "$password" ] || stop "There's no password for the key: put it as the secret RELEASE_KEY_PASSWORD into $where."

place=$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/signing.XXXXXX")
trap 'rm -rf "$place"' EXIT
trap 'exit 1' HUP INT TERM
# printf is part of the shell: neither shows in a list of what's running
printf '%s' "$key" | tr -d '[:space:]' | base64 -d > "$place/key" 2>/dev/null && [ -s "$place/key" ] ||
  stop "The secret RELEASE_KEY isn't a file in base64. Put the key again into $where."
printf '%s\n' "$password" > "$place/password"
unset key password

java=${JAVA_HOME:+$JAVA_HOME/bin/}
apksigner=$(find -L "${ANDROID_HOME:-none}/build-tools" -name apksigner 2>/dev/null | sort -V | tail -1) || true
[ -n "$apksigner" ] || stop "Android's build tools aren't here: ANDROID_HOME must name the folder of the Android SDK."
with=(-keystore "$place/key" -storepass:file "$place/password")
"${java}keytool" -exportcert -alias sanguity "${with[@]}" > "$place/certificate" 2>/dev/null ||
  stop "The key doesn't open. Either RELEASE_KEY_PASSWORD isn't its password, or RELEASE_KEY isn't a key named sanguity. Put both again into $where."
is=$(sha256sum < "$place/certificate" | cut -d' ' -f1)
[ "$is" = "$(tr -d ':[:space:]' < "$named" | tr '[:upper:]' '[:lower:]')" ] ||
  stop "The key in the environment isn't the one android/release-key.txt names, so nothing was signed. Phones take updates only from one key: put that one into $where."

mkdir -p "$to"
# Android 9 and up checks the newer kinds of signature: the first kind would only put files into the app, the fourth beside it
for file in "$from"/*.apk; do
  "$apksigner" sign --ks "$place/key" --ks-pass "file:$place/password" --ks-key-alias sanguity --v1-signing-enabled false --v4-signing-enabled false \
    --debuggable-apk-permitted false --out "$to/${file##*/}" "$file"
done
for file in "$from"/*.aab; do
  "${java}jarsigner" "${with[@]}" -digestalg SHA-256 -sigalg SHA256withRSA -signedjar "$to/${file##*/}" "$file" sanguity > /dev/null
done
echo "Signed: $(find "$to" -type f | wc -l) files"
