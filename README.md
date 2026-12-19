# WiiOS

A native SwiftUI frontend for a future iOS port of [Cemu](https://github.com/cemu-project/Cemu), the Wii U emulator.

## Project status

- [x] Native SwiftUI app shell
- [x] Cemu source linked as a Git submodule at `Cemu/`
- [x] Runtime import and private local storage for the user's `keys.txt`
- [x] GitHub Actions workflow that builds and packages an unsigned device IPA
- [ ] iOS-compatible Cemu core build
- [ ] Metal rendering integration with the iOS view lifecycle
- [ ] Game launch, input, audio, save data, and controller support

**The current app is a frontend scaffold, not a working emulator yet.** Game imports currently populate the in-memory library only; they do not launch titles.

## System keys

On first launch, WiiOS asks the user to choose their own `keys.txt` through the iOS Files picker. The selected file is copied into the app's private Application Support directory. It is not included in the source repository, CI build, or IPA artifact. The app accepts only a non-empty file named exactly `keys.txt`.

## Build

The `iOS IPA build` GitHub Actions workflow runs on pushes, pull requests, and manual dispatch. It builds for physical iOS devices and uploads an unsigned `WiiOS.ipa` artifact.

The IPA is unsigned so the repository does not need private Apple signing certificates. It must be signed by a sideloading tool before iOS can install it. Download the artifact from the completed Actions run; artifacts are retained for 14 days.

## Open in Xcode

1. Open `WiiOS.xcodeproj` on a Mac.
2. Select the `WiiOS` scheme and an iOS Simulator or device.
3. Build and run.

The app targets iOS 17.0 and uses SwiftUI.

## Cemu integration

Cemu is kept as an upstream submodule rather than copied into WiiOS. This keeps upstream history and licensing notices intact.

Cemu's current upstream build creates a desktop executable and requires desktop-oriented components, including wxWidgets. Its Apple configuration enables Metal, but the documented Apple build is a macOS build, not an iOS app target. WiiOS therefore needs a dedicated iOS core target that reuses the emulation components while excluding the desktop GUI and replacing platform services with iOS implementations.

See [IOS_PORT.md](IOS_PORT.md) for the porting plan.

## Licensing

WiiOS's own files are covered by the repository's Apache-2.0 license. Cemu remains a separate submodule under its upstream MPL-2.0 license, with its dependency-specific licenses applying as stated by Cemu. The repository-level license does not replace or relicense Cemu.
