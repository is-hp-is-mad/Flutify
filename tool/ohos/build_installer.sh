#!/bin/sh
# Builds ohos/native/installer, the library that signs an update and installs
# it on a HarmonyOS device, from the public OpenHarmony sources listed in
# ohos/native/installer/sources.txt.
#
#   sh tool/ohos/build_installer.sh            for the app, into ohos/entry/libs/arm64-v8a
#   sh tool/ohos/build_installer.sh host       a test program for this computer
#
# Needs git, perl, make, cmake and, for the app, OHOS_NDK_HOME (the "native"
# folder of the HarmonyOS SDK). The host build needs clang or gcc.
# Without this library the app works as before, only without in-app updates.
set -eu

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
MODULE="$ROOT/ohos/native/installer"
WORK="${FLUTIFY_INSTALLER_BUILD:-$ROOT/build/ohos-installer}"
TARGET="${1:-arm64-v8a}"

for tool in git perl make; do
  command -v "$tool" >/dev/null 2>&1 || { echo "Error: $tool is not in PATH." >&2; exit 1; }
done
JOBS=$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)

mkdir -p "$WORK/src"
grep -v '^#' "$MODULE/sources.txt" | while read -r name repository commit _; do
  [ -n "$name" ] || continue
  folder="$WORK/src/$name"
  if [ "$(git -C "$folder" rev-parse HEAD 2>/dev/null)" = "$commit" ] &&
     [ -f "$folder/.complete" ]; then
    continue
  fi
  echo "Fetching $repository at $commit"
  mkdir -p "$folder"
  git -C "$folder" init -q
  attempt=1
  until git -C "$folder" fetch -q --depth 1 "https://github.com/openharmony/$repository.git" "$commit"; do
    [ "$attempt" -lt 4 ] || { echo "Error: could not fetch $repository." >&2; exit 1; }
    sleep $((attempt * 3)); attempt=$((attempt + 1))
  done
  GIT_LFS_SKIP_SMUDGE=1 git -C "$folder" -c advice.detachedHead=false checkout -q -f FETCH_HEAD
  [ "$(git -C "$folder" rev-parse HEAD)" = "$commit" ] || { echo "Error: $repository is not at $commit." >&2; exit 1; }
  : > "$folder/.complete"
done

CMAKE=$(command -v cmake || true)
case "$TARGET" in
  host)
    openssl_target="linux-$(uname -m)"
    CC="${CC:-$(command -v clang || command -v gcc)}"
    AR=ar RANLIB=ranlib
    set -- "-DCMAKE_C_COMPILER=$CC"
    case "$CC" in *clang) set -- "$@" "-DCMAKE_CXX_COMPILER=$CC++" ;; esac
    ;;
  arm64-v8a)
    NDK="${OHOS_NDK_HOME:-}"
    [ -x "$NDK/llvm/bin/clang" ] || { echo "Error: set OHOS_NDK_HOME to the SDK's native folder." >&2; exit 1; }
    openssl_target=linux-aarch64
    CC="$NDK/llvm/bin/clang --target=aarch64-linux-ohos --sysroot=$NDK/sysroot"
    AR="$NDK/llvm/bin/llvm-ar" RANLIB="$NDK/llvm/bin/llvm-ranlib"
    # The SDK's own cmake knows the system it builds for.
    [ -x "$NDK/build-tools/cmake/bin/cmake" ] && CMAKE="$NDK/build-tools/cmake/bin/cmake"
    set -- "-DCMAKE_TOOLCHAIN_FILE=$NDK/build/cmake/ohos.toolchain.cmake" \
      -DOHOS_ARCH=arm64-v8a -DOHOS_STL=c++_static
    ;;
  *) echo "Unknown target: $TARGET (expected host or arm64-v8a)" >&2; exit 1 ;;
esac
[ -n "$CMAKE" ] || { echo "Error: cmake is not in PATH." >&2; exit 1; }

# Only the crypto half of OpenSSL, inside the library and not beside it.
openssl="$WORK/$TARGET/openssl"
if [ ! -f "$openssl/.complete" ]; then
  echo "Building OpenSSL for $TARGET"
  mkdir -p "$openssl"
  (
    cd "$openssl"
    export CC AR RANLIB
    perl "$WORK/src/openssl/Configure" "$openssl_target" --release no-shared no-module \
      no-tests no-engine no-ssl no-tls no-dtls no-ui-console no-dso
    make -j"$JOBS" build_generated libcrypto.a
  ) > "$openssl.log" 2>&1 || { tail -40 "$openssl.log" >&2; exit 1; }
  : > "$openssl/.complete"
fi

echo "Building the installer for $TARGET"
"$CMAKE" -S "$MODULE" -B "$WORK/$TARGET/installer" "$@" \
  -DCMAKE_BUILD_TYPE=Release "-DSOURCES_DIR=$WORK/src" "-DOPENSSL_BUILD=$openssl" > "$WORK/$TARGET/cmake.log" ||
  { cat "$WORK/$TARGET/cmake.log" >&2; exit 1; }
"$CMAKE" --build "$WORK/$TARGET/installer" -j "$JOBS" > "$WORK/$TARGET/build.log" 2>&1 ||
  { grep -E -A6 'error:|undefined' "$WORK/$TARGET/build.log" | head -80 >&2; exit 1; }

if [ "$TARGET" = host ]; then
  echo "Built $WORK/host/installer/installer_cli"
  exit 0
fi
library="$ROOT/ohos/entry/libs/$TARGET/libflutify_installer.so"
mkdir -p "$(dirname "$library")"
"$NDK/llvm/bin/llvm-strip" -o "$library" "$WORK/$TARGET/installer/libflutify_installer.so"
echo "Built $library"
