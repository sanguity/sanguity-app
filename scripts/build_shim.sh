#!/usr/bin/env bash
# Trial: android/app/src/main/cpp/reader.c, for the simulated phone, with the NDK on the machine.
set -euo pipefail
cd "$(dirname "$0")/.."
ndk=${ANDROID_NDK_LATEST_HOME:-${ANDROID_NDK_HOME:-$(ls -d "$ANDROID_HOME"/ndk/* | sort -V | tail -1)}}
out=android/app/src/main/jniLibs/x86_64
mkdir -p $out
"$ndk/toolchains/llvm/prebuilt/linux-x86_64/bin/clang" --target=x86_64-linux-android28 -std=c11 -O2 -Wall -Wextra -Wno-unused-parameter \
  -shared -fPIC -Wl,-z,max-page-size=16384 -Wl,-soname,libreader.so -o $out/libreader.so android/app/src/main/cpp/reader.c -ldl
ls -la $out
