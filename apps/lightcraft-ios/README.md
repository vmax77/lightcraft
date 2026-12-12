# LightCraft for iPhone (proof of concept, this fork only)

A SwiftUI iPhone app that edits a photo from the photo library with the LightCraft Rust engine:
pick a photo, move **Exposure**, tap **Save** to store the edit in Photos (Photos keeps the original, so
Revert works there).

This is not for upstream: `AGENTS.md` says native Craft apps are Rust only, and this app's UI is Swift.

## Layout

- `src/lib.rs`: the safe Rust side (`Editor`: open, set Exposure, render a JPEG through `lightcraft_engine::export`).
- `src/ffi.rs`, `include/lightcraft.h`: the small C interface Swift calls. The only `unsafe` here.
- `ios/`: the SwiftUI app and its XcodeGen spec (`project.yml`).
- `build-ios.sh`: builds the Rust code for iPhone and the Simulator as `build/LightCraftCore.xcframework`.

## Build and run (macOS with Xcode)

```sh
rustup target add aarch64-apple-ios aarch64-apple-ios-sim
brew install xcodegen
apps/lightcraft-ios/build-ios.sh
cd apps/lightcraft-ios/ios && xcodegen generate && open LightCraft.xcodeproj
```

In Xcode, pick your team under Signing & Capabilities, then run on an iPhone or the Simulator.

## Status

- The Rust bridge has tests (`cargo test -p lightcraft-ios`) and builds for `aarch64-apple-ios` and
  `aarch64-apple-ios-sim`.
- The Swift code has not been compiled or run yet: that needs a Mac with Xcode.
- Each slider change renders a 1600-pixel JPEG through the export path, so it is not live-fast. Save renders
  at full size. SAM masking and AI denoise are not included.
