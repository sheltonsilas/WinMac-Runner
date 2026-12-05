# macOS apps — coming soon

<p align="center">
  <img src="../images/macos-roadmap.svg" alt="What WinMac-Runner already provides and what is still missing before a macOS .app can run" width="100%">
</p>

Madeira runs **Windows** programs. It does not run macOS apps, and this fork does
not add that. What it does add is a clear place to track the work:
[WinMac-Runner](https://github.com/sheltonsilas/WinMac-Runner), which already
contains the macOS-side foundation.

This page says exactly what exists, what does not, and why the gap is large. It
is a roadmap, not a release note.

## Why Windows works and macOS does not

Windows support is not something Madeira invented. **Wine** is a complete,
decades-old reimplementation of the Windows API: kernel32, user32, gdi32, the
registry, the loader, the lot. FEX-Emu handles the instruction set, DXMT handles
the graphics, and Wine handles everything above them.

macOS has no Wine. There is no independent reimplementation of AppKit, of the
Objective-C runtime, or of the Mach-O dynamic linker that you can drop in. A
macOS app therefore needs its own engine, and that engine is the missing piece.

## What WinMac-Runner already has

These are real, working components, not placeholders:

| Component | Size | What it does |
|---|---|---|
| `MachOLoader` | 328 lines | Parses 64-bit Mach-O headers, `LC_SEGMENT_64`, `LC_LOAD_DYLIB`, `LC_RPATH`, symbols and dependencies |
| `MacOSAppBundle` | 163 lines | Reads `Contents/Info.plist`, `CFBundleExecutable`, `LSMinimumSystemVersion`, and extracts ICNS icons |
| `DyldStub` | 136 lines | Resolves `@executable_path`, `@loader_path` and `@rpath`, with about 23 frameworks mapped to shims |
| `CocoaAPIShim` | 218 lines | Registers roughly 100 AppKit and Foundation API names as stubs |
| `MacOSCompatibilityLayer` | 61 lines | Maps segments into interpreter memory, sets up a stack, resolves dependencies, starts execution |

That is a genuine bundle inspector and loader. You can point it at a `.app` and
it will tell you the architecture, the dependencies and the entry point.

## What is still missing

| Gap | Why it blocks a real app |
|---|---|
| **A real execution engine** | `InterpreterEngine` implements 42 opcodes. A real arm64 macOS binary needs the full instruction set, and at a speed that is usable |
| **The Objective-C runtime** | `objc_msgSend`, class and method resolution, categories, and the ARC entry points. Almost every AppKit call goes through it |
| **Real AppKit, not stubs** | Mapping `NSWindow` to `UIWindow` needs layout, event routing, menus and a responder chain. Stubs return values; they do not draw |
| **Code signing and library validation** | macOS binaries expect a valid signature and hardened-runtime behaviour; sideloaded code has neither |
| **A graphics path** | Metal exists on iOS, but the AppKit drawing model on top of it does not |

## Status

| Milestone | State |
|---|---|
| Inspect a `.app` bundle and report architecture and dependencies | **Works** in WinMac-Runner |
| Map segments and resolve dylib paths | **Works** in WinMac-Runner |
| Execute a trivial Mach-O that returns a value | **Partially** — limited by the 42-opcode interpreter |
| Launch a real AppKit application | **Not started** |
| Ship macOS support in Madeira | **Not planned here** |

## How this relates to Madeira

They are separate projects with separate jobs:

- **Madeira** (this fork) runs Windows programs through Wine, FEX and DXMT. It is
  the supported path today.
- **WinMac-Runner** explores macOS app bundles and carries the loader, the dyld
  stub and the Cocoa shim. It is where macOS work belongs.

Keeping them apart is deliberate. Wine is a mature dependency that Madeira can
rely on; a macOS engine is research, and mixing unfinished research into the
Windows path would make the working thing less reliable.

## Following along

- WinMac-Runner: https://github.com/sheltonsilas/WinMac-Runner
- Its CI builds an unsigned IPA on every push to `main` and publishes it to a
  `latest` pre-release, the same pattern this repo uses.

If macOS support ever becomes real, it will be announced in WinMac-Runner first.
Nothing in this repository promises a date.
