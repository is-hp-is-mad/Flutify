#!/usr/bin/env bash
# Compiles rust/flutify_core for HarmonyOS / OpenHarmony (OHOS) and copies
# librust_lib_flutify.so into ohos/entry/libs/<abi>/. Runs on Linux, macOS and
# on a HarmonyOS PC itself.
#
# Environment variable:
#   OHOS_NDK_HOME  Path to the HarmonyOS / OpenHarmony native NDK directory.
#                  Optional when DEVECO_SDK_HOME is set, and on a HarmonyOS PC
#                  with Harmonybrew's ohos-sdk or the system's command line tools.
#
# Usage:
#   ./tool/build_rust_ohos.sh [arm64-v8a|x86_64|all] [--debug]
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CRATE_DIR="$ROOT_DIR/rust/flutify_core"
OHOS_LIBS_DIR="$ROOT_DIR/ohos/entry/libs"

ABI="${1:-arm64-v8a}"
PROFILE="release"
CARGO_FLAGS="--release"
if [[ "${2:-}" == "--debug" || "$ABI" == "--debug" ]]; then
  PROFILE="debug"
  CARGO_FLAGS=""
  if [[ "$ABI" == "--debug" ]]; then
    ABI="arm64-v8a"
  fi
fi

HOST_IS_HARMONYOS=false
[[ "$(uname -s)" == "HarmonyOS" ]] && HOST_IS_HARMONYOS=true

# Prints the first NDK found in the usual places.
find_ndk() {
  local candidates=()
  if $HOST_IS_HARMONYOS && command -v brew >/dev/null; then
    # First, because the system only runs signed programs and this linker signs
    # what it produces, including the build scripts cargo runs on the way.
    candidates+=("$(brew --prefix 2>/dev/null)/opt/ohos-sdk/native")
  fi
  if [[ -n "${DEVECO_SDK_HOME:-}" ]]; then
    candidates+=("$DEVECO_SDK_HOME/default/openharmony/native")
  fi
  if $HOST_IS_HARMONYOS; then
    candidates+=(/data/service/hnp/hmos-clt.org/hmos-clt_*/sdk/default/openharmony/native)
  fi
  local dir
  for dir in ${candidates[@]+"${candidates[@]}"}; do
    if [[ -d "$dir/llvm/bin" && -d "$dir/sysroot" ]]; then
      echo "$dir"
      return
    fi
  done
}

OHOS_NDK_HOME="${OHOS_NDK_HOME:-$(find_ndk)}"
if [[ -z "$OHOS_NDK_HOME" ]]; then
  echo "Error: no HarmonyOS NDK found, set OHOS_NDK_HOME." >&2
  echo "Example: export OHOS_NDK_HOME=/path/to/openharmony/native" >&2
  exit 1
fi
if ! command -v cargo >/dev/null; then
  echo "Error: cargo is not in PATH." >&2
  if $HOST_IS_HARMONYOS; then
    echo "Install Rust with Harmonybrew: brew install rust ohos-sdk" >&2
  else
    echo "Install Rust from https://rustup.rs" >&2
  fi
  exit 1
fi

LLVM_BIN="$OHOS_NDK_HOME/llvm/bin"
SYSROOT="$OHOS_NDK_HOME/sysroot"
if [[ ! -d "$LLVM_BIN" || ! -d "$SYSROOT" ]]; then
  echo "Error: invalid OHOS_NDK_HOME ($OHOS_NDK_HOME); expected llvm/bin and sysroot." >&2
  exit 1
fi

build_target() {
  local abi="$1"
  local rust_triple=""
  local clang_target=""
  local env_prefix=""

  case "$abi" in
    arm64-v8a)
      rust_triple="aarch64-unknown-linux-ohos"
      clang_target="aarch64-linux-ohos"
      env_prefix="AARCH64_UNKNOWN_LINUX_OHOS"
      ;;
    x86_64)
      rust_triple="x86_64-unknown-linux-ohos"
      clang_target="x86_64-linux-ohos"
      env_prefix="X86_64_UNKNOWN_LINUX_OHOS"
      ;;
    *)
      echo "Unsupported OHOS ABI: $abi (expected arm64-v8a, x86_64, or all)" >&2
      exit 1
      ;;
  esac

  local wrapper_dir="$ROOT_DIR/build/ohos-rust-wrappers"
  mkdir -p "$wrapper_dir"
  local linker_wrapper="$wrapper_dir/${clang_target}-clang.sh"
  cat > "$linker_wrapper" <<EOF
#!/usr/bin/env bash
exec "$LLVM_BIN/clang" --target=${clang_target} --sysroot="$SYSROOT" "\$@"
EOF
  chmod +x "$linker_wrapper"

  echo "Building rust_lib_flutify for $rust_triple ($PROFILE)..."
  # A HarmonyOS PC has no rustup: its Rust comes with the arm64 target only.
  if command -v rustup >/dev/null; then
    rustup target add "$rust_triple" >/dev/null 2>&1 || true
  fi

  (
    cd "$CRATE_DIR"
    export "CARGO_TARGET_${env_prefix}_LINKER=$linker_wrapper"
    export "CC_${rust_triple//-/_}=$linker_wrapper"
    export "AR_${rust_triple//-/_}=$LLVM_BIN/llvm-ar"
    export "RANLIB_${rust_triple//-/_}=$LLVM_BIN/llvm-ranlib"
    # shellcheck disable=SC2086
    cargo build --target "$rust_triple" $CARGO_FLAGS
  )

  local out_dir="$OHOS_LIBS_DIR/$abi"
  mkdir -p "$out_dir"
  cp "$CRATE_DIR/target/$rust_triple/$PROFILE/librust_lib_flutify.so" "$out_dir/librust_lib_flutify.so"
  echo "Installed $out_dir/librust_lib_flutify.so"
}

if [[ "$ABI" == "all" ]]; then
  build_target "arm64-v8a"
  build_target "x86_64"
else
  build_target "$ABI"
fi
