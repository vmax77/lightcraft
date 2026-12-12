#!/bin/sh
# Builds the Rust bridge for iPhone and the Simulator and packs it as an XCFramework.
# Needs macOS with Xcode, and: rustup target add aarch64-apple-ios aarch64-apple-ios-sim
set -eu
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
target_dir=${CARGO_TARGET_DIR:-$root/target}
out=$here/build
for t in aarch64-apple-ios aarch64-apple-ios-sim; do
  cargo build --manifest-path "$root/Cargo.toml" -p lightcraft-ios --profile dist --target "$t"
done
rm -rf "$out/LightCraftCore.xcframework"
mkdir -p "$out"
xcodebuild -create-xcframework \
  -library "$target_dir/aarch64-apple-ios/dist/liblightcraft_ios.a" -headers "$here/include" \
  -library "$target_dir/aarch64-apple-ios-sim/dist/liblightcraft_ios.a" -headers "$here/include" \
  -output "$out/LightCraftCore.xcframework"
echo "Built $out/LightCraftCore.xcframework"
