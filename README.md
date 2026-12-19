# WiiOS

A native SwiftUI Wii U game library built around the Cemu project.

## Library

Import Wii U game files (.wud, .wux, .wua, .rpx) or an extracted title folder. When a title's meta/meta.xml is available, WiiOS reads its localized name, title ID, and region. The library uses the title's iconTex.tga artwork when available and saves imported entries locally.

## System

- JIT availability indicator
- Local keys.txt import and storage

## Build

Open WiiOS.xcodeproj in Xcode and build the WiiOS scheme. The project targets iOS 17.0 and uses SwiftUI.

GitHub Actions creates an unsigned device IPA. Sign it with your preferred sideloading workflow before installing it.

## Cemu

Cemu is included as an upstream Git submodule at Cemu/. Its upstream licensing and notices remain intact.

## Licensing

WiiOS's own files are covered by Apache-2.0. Cemu remains under its upstream MPL-2.0 license, with its dependency licenses applying independently.
