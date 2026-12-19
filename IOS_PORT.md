# iOS Cemu port plan

## Current facts

The upstream Cemu project is C++20 and its current top-level CMake configuration builds a desktop `CemuBin` executable. The source tree also adds a `gui` target and currently requires wxWidgets. Its Apple configuration enables the Metal backend by default, but the documented Apple build is for macOS, not iOS.

That means **Metal support alone does not make the current Cemu target iOS-compatible**.

## WiiOS architecture

```
SwiftUI app
  ├─ Library / file import
  ├─ Emulator screen and touch controls
  └─ Objective-C++ bridge (C ABI)
       └─ WiiOSCore static library
            └─ selected Cemu emulation components
                 ├─ Cafe / CPU / memory
                 ├─ GPU command processing
                 ├─ Metal renderer adaptation
                 ├─ iOS audio + input adapters
                 └─ save/config storage adapters
```

The SwiftUI app should own navigation, file selection, lifecycle, and touch UI. Cemu should remain the emulation core. The bridge should expose a small stable C interface rather than letting Swift call C++ internals directly.

## Porting sequence

1. **Build boundary:** create a dedicated iOS static-library target; do not build the desktop `CemuBin` or wxWidgets GUI.
2. **Dependency audit:** identify which current Cemu dependencies can build for iOS and replace or disable desktop-only services.
3. **Renderer:** adapt the existing Metal path to an iOS `MTKView`/Metal layer and iOS GPU resource constraints. Do not route through MoltenVK as a shortcut.
4. **Platform services:** provide iOS implementations for filesystem paths, audio output, controller/touch input, and app lifecycle.
5. **Bridge:** expose initialization, load, run/pause, render-surface, input, and shutdown operations to Swift.
6. **Validation:** first boot homebrew/test content, then validate individual subsystems before attempting commercial game compatibility.

## Current runtime status

`WiiOS/CoreRuntime.swift` intentionally reports that the core is not initialized. It is a placeholder boundary only; it does not claim that Cemu has been ported or that games can run on iOS yet.
