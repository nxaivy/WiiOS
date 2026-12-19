# WiiOS

A native SwiftUI frontend for a future iOS port of [Cemu](https://github.com/cemu-project/Cemu), the Wii U emulator.

## Project status

- [x] Native iOS Xcode project and SwiftUI app shell
- [x] Cemu source linked as a Git submodule at `Cemu/`
- [x] Initial game-library UI and file import picker
- [x] Runtime boundary reserved for the native emulator bridge
- [ ] iOS-compatible Cemu core build
- [ ] Metal rendering integration with the iOS view lifecycle
- [ ] Game launch, input, audio, save data, and controller support

**The current app is a frontend scaffold, not a working emulator yet.** Importing a file currently adds it to the in-memory library list; it does not launch a game.

## Open the app

1. Open `WiiOS.xcodeproj` in Xcode on a Mac.
2. Select the `WiiOS` scheme and an iOS Simulator or device.
3. Build and run.

The app targets iOS 17.0 and uses SwiftUI.

## Cemu integration

Cemu is kept as an upstream submodule rather than copied into WiiOS. This keeps upstream history and licensing notices intact.

Cemu's current upstream build creates a desktop executable and requires desktop-oriented components, including wxWidgets. Its Apple configuration enables Metal, but the documented Apple build is a macOS build, not an iOS app target. WiiOS therefore needs a dedicated iOS core target that reuses the emulation components while excluding the desktop GUI and replacing platform services with iOS implementations.

See [IOS_PORT.md](IOS_PORT.md) for the porting plan.

## Licensing

WiiOS's own files are covered by the repository's Apache-2.0 license. Cemu remains a separate submodule under its upstream MPL-2.0 license, with its dependency-specific licenses applying as stated by Cemu. The repository-level license does not replace or relicense Cemu.
