#!/bin/bash
# Build the native installation library for iPhoneOS arm64:
#   NativeInstall/build/libksign_native.a   Rust staticlib: NativeInstall + idevice (MIT)
# Adapted from iPadn's scripts/build_native_install.sh (GPL-2.0-or-later).
# Pure Rust, so it cross-compiles on macOS and Linux without an Apple SDK.
set -euo pipefail

project_root="$(cd "$(dirname "$0")/.." && pwd)"
output="$project_root/NativeInstall/build"
target="aarch64-apple-ios"
# Rust's standard library for this target is built for a newer iOS than the
# app supports unless the deployment target is stated.
export IPHONEOS_DEPLOYMENT_TARGET="16.0"
# Kept out of the source tree; override to reuse a cache.
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$project_root/NativeInstall/.build}"

if ! command -v cargo >/dev/null 2>&1; then
  echo "cargo not found, installing a minimal Rust toolchain..."
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal --default-toolchain stable
  # shellcheck disable=SC1091
  source "$HOME/.cargo/env"
fi

command -v cargo >/dev/null 2>&1 || { echo "cargo is required to build the native installation library." >&2; exit 1; }
if command -v rustup >/dev/null 2>&1; then
  rustup target list --installed 2>/dev/null | grep -qx "$target" || rustup target add "$target"
fi

rm -rf "$output"
mkdir -p "$output"
cargo build --manifest-path "$project_root/NativeInstall/Cargo.toml" --locked --release --target "$target"
cp "$CARGO_TARGET_DIR/$target/release/libksign_native.a" "$output/libksign_native.a"

# The app resolves KsignNative* with dlsym, so the archive is force-loaded and
# its globals kept through dead stripping.
for symbol in KsignNativeInstall KsignNativeLookup KsignNativeList KsignNativeCancel KsignNativeFree KsignNativePair KsignNativePairCancel; do
  grep -aq "_$symbol" "$output/libksign_native.a" || { echo "missing symbol $symbol" >&2; exit 1; }
done
cp "$project_root/NativeInstall/LICENSE-idevice.txt" "$output/idevice-MIT.txt"
echo "-Wl,-force_load,$output/libksign_native.a -Wl,-export_dynamic -lresolv -liconv" > "$output/link-flags.txt"
du -h "$output"/*.a
echo "Native installation library built in $output"
