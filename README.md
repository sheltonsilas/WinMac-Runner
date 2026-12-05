# WinMacrunner

**Run macOS and Windows applications on iOS.**

WinMacrunner is a sideload-only iOS app that provides macOS and Windows compatibility layers to execute Mac/Windows desktop applications on iPhone and iPad. It uses JIT compilation (via StikJIT) with an interpreter fallback inspired by UTM SE.

## Architecture

### Core Engine
- **JIT Manager** — Detects JIT availability via MAP_JIT, CS_DEBUGGED (StikJIT), and the Universal JIT Protocol (TXM/SPTM). Falls back to software interpretation when JIT is unavailable.
- **Interpreter Engine** — A partial x86_64 interpreter: register file, virtual memory, flag computation and stack operations, covering **42 opcodes**. Enough to inspect and step through a binary; not yet enough to run a real application.
- **Binary Loader** — Identifies binary format (Mach-O vs PE) by reading magic bytes.

### macOS Compatibility Layer
- **Mach-O Loader** — Parses 64-bit Mach-O headers, load commands (`LC_SEGMENT_64`, `LC_LOAD_DYLIB`, `LC_RPATH`), segments, symbols, and dependencies.
- **Cocoa API Shim** — Roughly 100 AppKit/Cocoa API names registered as stubs (NSWindow→UIWindow, NSView→UIView, NSApplication, CoreGraphics, NSFileManager, etc.). These return values; they do not draw.
- **Dyld Stub** — Dynamic linker emulation: resolves @executable_path, @loader_path, @rpath references and maps **23** system frameworks to shims.
- **App Bundle Parser** — Reads macOS .app bundle Info.plist, extracts icons from ICNS files, detects architecture.

See [docs/MACOS-COMING-SOON.md](docs/MACOS-COMING-SOON.md) for what still blocks a real
AppKit app: a full execution engine, the Objective-C runtime, real AppKit behaviour
and code signing.

### Windows Compatibility Layer
- **PE Loader** — Parses PE/COFF headers (PE32 and PE32+), sections, import tables, export tables, and extracts icons.
- **Wine API Bridge** — Wine-inspired Windows API translation with 150+ stubs across kernel32.dll, user32.dll, gdi32.dll, ntdll.dll, advapi32.dll, ole32.dll, msvcrt.dll, ws2_32.dll, shell32.dll, and comctl32.dll.
- **DirectX→Metal Bridge** — Translates Direct3D 9/10/11 concepts to Metal: device creation, swap chains, vertex/index buffers, shader compilation (HLSL→MSL), viewports, draw calls, and presentation.
- **Registry Stub** — Windows registry emulation with HKLM and HKCU hives pre-populated with Windows version defaults.

### UI
- **Library** — Grid view of imported apps with platform filter, search, compatibility ratings (Platinum/Gold/Silver/Bronze/Broken), and file import.
- **Running Apps** — Live view of all running instances with memory usage, uptime, and instruction count.
- **App Instance View** — Per-instance window with MTKView canvas placeholder, status bar, memory gauge.
- **Settings** — JIT mode, interpreter configuration, macOS layer info, Windows version/DirectX settings, instance limits, compatibility flags.
- **Import** — Drag-and-drop or Files picker for .app bundles, .exe files; automatic binary analysis and compatibility rating.

## Sideloading

WinMacrunner requires sideloading because it uses JIT compilation. Install via:

### AltStore / AltServer
1. Install [AltServer](https://altstore.io/) on your Mac/PC
2. Connect your iOS device
3. Download the unsigned .ipa built by GitHub Actions (see below), or build it from Xcode
4. Install via AltStore

### TrollStore (iOS 14.0–16.6.1, 17.0)
1. Install [TrollStore](https://github.com/opa334/TrollStore)
2. Build the .ipa
3. Open in TrollStore — apps persist through reboots

### StikJIT (iOS 17.4+)
For JIT activation on iOS 17.4+:
1. Install via AltStore or Sideloadly
2. Use [StikJIT](https://github.com/verygenericname/StikJIT) to enable JIT
3. WinMacrunner auto-detects JIT via CS_DEBUGGED flag

## JIT Activation

WinMacrunner checks for JIT in this order:
1. **MAP_JIT** — mmap with PROT_EXEC (available when properly entitled)
2. **CS_DEBUGGED** — StikJIT/debugger sets this flag (iOS 17.4+)
3. **Universal JIT Protocol** — TXM/SPTM trap (future iOS versions)
4. **Interpreter fallback** — Software x86_64 interpretation (slower but always works)

## Building from Source

The Xcode project is generated with [XcodeGen](https://github.com/yonaskolb/XcodeGen) from `swift_space/project.yml`.

```bash
git clone https://github.com/sheltonsilas/WinMac-Runner.git
cd WinMac-Runner/swift_space
brew install xcodegen
xcodegen generate
xcodebuild -project WinMacrunner.xcodeproj -scheme WinMacrunner -sdk iphoneos -configuration Release
```

Requires Xcode 16+ (iOS 18 SDK).

## Building an unsigned IPA (GitHub Actions)

Every push to `main` (or a manual run via **Actions → Build unsigned IPA → Run workflow**) runs
`.github/workflows/build-ipa.yml` on a macOS runner. It generates the project with XcodeGen, builds a
Release build for a generic iOS device with code signing disabled, and packages `WinMacrunner.app`
into `Payload/` → `WinMacrunner-unsigned.ipa`.

Download the IPA from either:
- **Actions** tab → latest successful *Build unsigned IPA* run → **Artifacts** → `WinMacrunner-unsigned-ipa` (a zip containing the `.ipa`; requires being signed in to GitHub), or
- **Releases** → `latest` pre-release → `WinMacrunner-unsigned.ipa`.

The IPA is **unsigned**, so it cannot be installed directly. Sign and sideload it on your iPad with
[SideStore](https://sidestore.io/), [AltStore](https://altstore.io/) or [Sideloadly](https://sideloadly.io/)
(e.g. in SideStore: **My Apps → + → pick the .ipa**). These tools re-sign it with your Apple ID.

## Requirements
- iOS 18.0+ (iPhone or iPad)
- Sideloading method (AltStore, TrollStore, or similar)
- StikJIT or debugger for hardware JIT (optional — interpreter works without it)

## License

GPL-3.0 — Compatible with Wine and Madeira forks.

## Credits

Inspired by:
- [Wine](https://www.winehq.org/) — Windows API compatibility layer
- [UTM / UTM SE](https://getutm.app/) — iOS virtualization and interpreter approach
- [Henge](https://github.com/nicemicro/henge) — Wine on iOS proof of concept
- [Madeira](https://github.com/nicemicro/madeira) — Wine-based Windows app execution on iOS
- [StikJIT](https://github.com/verygenericname/StikJIT) — JIT activation for sideloaded apps
