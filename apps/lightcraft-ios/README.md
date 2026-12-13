# LightCraft for iPhone (proof of concept, this fork only)

A SwiftUI iPhone app that edits a photo from the photo library with the LightCraft Rust engine:
the main page shows the library as a grid; tap a photo, move the sliders, tap **Save** to store the edit in Photos (Photos keeps the original, so
Revert works there).

The edit sliders are grouped in tabs that follow the desktop app's sections. The sliders come from the
engine (`develop.controls`), the same specs the desktop sliders use. A tab is one file in
`ios/LightCraft/Tabs/` plus one entry in `EditTab.all` (`ios/LightCraft/Control.swift`). Double-tap a slider's name
to reset it, or tap its number to type a value. One slider shows at a time: scroll the strip of controls
sideways and tap one to show its slider; **Reset** resets the whole photo.

The **Tone Curve** tab slides the renderer's curve up from the tab bar as a translucent, screen-wide square over the
photo; tap the Tone Curve tab again to slide it down (and up again). Drag a dot up or down to bend its
region (Shadows, Darks, Lights, Highlights), or a tab under a dashed line sideways to move that split.

The **Crop** tab has buttons for the crop aspect, turning the aspect, auto straighten, rotate, flip and
reset, plus the Straighten slider and the Transform sliders. On this tab the photo shows uncropped with the
crop box: drag a corner to resize it (a locked aspect is kept), or drag inside to move it.

The **HDR** tab turns HDR editing on or off (the desktop's HDR switch). On, it shows HDR Headroom and the
SDR Rendition sliders, the preview is an HDR JPEG (gain map), and Save writes one.

This is not for upstream: `AGENTS.md` says native Craft apps are Rust only, and this app's UI is Swift.

## Layout

- `src/lib.rs`: the safe Rust side (`Editor`: open, set Exposure, render a JPEG through `lightcraft_engine::export`).
- `src/ffi.rs`, `include/lightcraft.h`: the small C interface Swift calls, including `lc_editor_command` (any
  engine command by id, with JSON). The only `unsafe` here.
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
- Each slider change (after a short pause) renders a 1600-pixel JPEG through the export path, so it is not live-fast. Save renders
  at full size. SAM masking and AI denoise are not included.
