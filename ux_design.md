# WinMacrunner — UX Spec

## Architecture Overview (frontend-only)
- App entry: `WinMacrunnerApp` declares two scenes:
  1. `WindowGroup { RootView() }` — main window.
  2. `WindowGroup(id: "instance", for: UUID.self) { $instanceID in AppInstanceView(instanceID: instanceID) }` — one window per running app instance (iPad multi-window; on iPhone the same view is presented as a fullScreenCover instead).
- `.modelContainer(for: [InstalledApp.self, AppInstance.self, UserSettings.self])` attached to both scenes.
- Engine services (plain Swift, `@Observable` where UI observes them), files under `Sources/Engine/`:
  - `JITManager` (`@Observable`, singleton via environment): `status: JITStatus` (`.active`, `.interpreterFallback`, `.unavailable`), `detectionDetail: String`, `func refresh()`. Detection order: (1) if `UserSettings.jitMode == .forceInterpreter` → `.interpreterFallback`; (2) check `CS_DEBUGGED` flag via `csops` (StikJIT-style attach, iOS 17.4+) → `.active`; (3) `UniversalJITProtocol` stub for iOS 26/27 (TXM/SPTM) returns false → continue; (4) if interpreter enabled → `.interpreterFallback`; else `.unavailable`.
  - `InterpreterEngine`: `RegisterFile` (RAX–R15, RIP, RFLAGS, XMM0–15), `InstructionDecoder` (prefixes, REX, ModRM/SIB, common opcode subset), `MemoryMapper` (page-granular virtual map, budget from settings). Runs on a dedicated `Thread` per instance; emits `ExecutionEvent` (log line, framebuffer update, state change, fault) via `AsyncStream`.
  - `BinaryLoader` protocol with `MachOLoader` (LC_SEGMENT_64, LC_LOAD_DYLIB, LC_MAIN, LC_RPATH, LC_UUID, fat headers) and `PELoader` (DOS header, NT headers, optional header, section table, import/export tables).
  - `MacOSAppBundle` (reads Contents/Info.plist: CFBundleName, CFBundleIdentifier, CFBundleShortVersionString, CFBundleExecutable, CFBundleIconFile → extracts .icns largest PNG rep).
  - `DyldStub` (resolves @rpath/@executable_path/@loader_path against bundle Frameworks + shim table), `CocoaAPIShim` (NSApplication→UIApplication lifecycle bridge, NSWindow→UIWindow scene, NSView→UIView).
  - `WineAPIBridge` (kernel32/user32/gdi32/ntdll stub tables; wineserver runs as a thread inside the process), `DirectXMetalBridge` (D3D9/10/11 → MTLDevice; renders into the instance's MTKView), `RegistryStub` (in-memory HKLM/HKCU/HKCR/HKU tree, seeded per instance).
  - `BinaryAnalyzer`: produces `AnalysisReport` (format, architectures, entry point, segments/sections, dependencies with resolved/unresolved flag) and computes compatibility rating.
  - `AppInstanceManager` (`@Observable`): `launch(app:)`, `pause(id)`, `resume(id)`, `stop(id)`, tracks live engine handles keyed by `AppInstance.id`, enforces `maxConcurrentInstances` and per-instance memory budget, writes status/memory to SwiftData every 1 s.
- Storage: imported payloads copied into `Application Support/Library/<InstalledApp.id>/` (zips extracted with `Archive`-free approach: use `FileManager` + `NSFileCoordinator` `.forUploading` reverse — implement minimal ZIP central-directory reader in `Sources/Engine/ZipExtractor.swift` using `Compression` framework for deflate). Each instance gets sandbox container `Application Support/Containers/<InstalledApp.id>/` with `Home/`, `Library/Preferences/` (macOS) or `drive_c/windows`, `drive_c/users/user` (Windows).

## SwiftData Models (`Sources/Models/`)

**InstalledApp** (@Model)
| Field | Type | Notes |
|---|---|---|
| id | UUID | @Attribute(.unique) |
| name | String | bundle name or .exe filename without extension |
| bundleIdentifier | String? | macOS only |
| version | String? | CFBundleShortVersionString or PE FileVersion |
| platform | AppPlatform (String raw: macOS, windows) | |
| architecture | String | e.g. "x86_64", "arm64", "i386", "x86_64+arm64" |
| binaryFormat | String | "Mach-O 64", "Mach-O Fat", "PE32", "PE32+" |
| relativePath | String | path to executable relative to app library folder |
| iconData | Data? | @Attribute(.externalStorage), PNG |
| compatibilityRating | CompatibilityRating (String raw: platinum, gold, silver, bronze, broken) | |
| dependencyCount | Int | |
| unresolvedDependencyCount | Int | |
| entryPoint | String | hex string |
| fileSize | Int64 | bytes |
| compatibilityFlags | [String] | per-app flags selected in detail |
| dateAdded | Date | |
| lastLaunched | Date? | |
| instances | [AppInstance] | @Relationship(deleteRule: .cascade, inverse: \AppInstance.app) |

**AppInstance** (@Model)
| Field | Type | Notes |
|---|---|---|
| id | UUID | unique |
| app | InstalledApp? | |
| status | InstanceStatus (String raw: loading, running, paused, crashed, stopped) | |
| executionMode | String | "JIT" or "Interpreter" captured at launch |
| memoryUsageBytes | Int64 | |
| memoryLimitBytes | Int64 | |
| windowSceneID | String? | UIScene persistentIdentifier when shown in its own window |
| instructionsExecuted | Int64 | |
| lastFault | String? | e.g. "Unimplemented opcode 0F 38 F1 at 0x100003A20" |
| startedAt | Date | |
| endedAt | Date? | |

On app launch, any instance with status loading/running/paused is set to stopped (engines don't survive process death). Stopped/crashed instances older than 24 h are deleted.

**UserSettings** (@Model, singleton — fetched-or-created on first launch)
| Field | Type | Default |
|---|---|---|
| jitMode | JITMode (auto, forceInterpreter) | auto |
| interpreterEnabled | Bool | true |
| interpreterBlockCacheMB | Int | 64 (16–256) |
| traceLogging | Bool | false |
| perInstanceMemoryMB | Int | 1024 (256–4096, step 256) |
| maxConcurrentInstances | Int | 2 (1–4) |
| defaultCompatibilityFlags | [String] | [] |
| windowsVersionReported | String | "Windows 10" (Windows 7, Windows 10, Windows 11) |
| directXEnabled | Bool | true |

Compatibility flags (fixed list, `CompatibilityFlag` enum): `skipCodeSignatureChecks`, `stubMissingImports`, `forceSingleThread`, `disableAudio`, `lowResolutionFramebuffer`, `verboseAPILogging`.

Compatibility rating rule (BinaryAnalyzer): broken if architecture unsupported (e.g. PPC, ARM32 PE) or no entry point; else ratio = resolved/total deps: ≥0.95 platinum, ≥0.8 gold, ≥0.6 silver, else bronze. arm64 Mach-O caps at gold (native-code path unavailable outside sandbox).

<screens>

### 1. RootView (`Sources/Views/RootView.swift`)
- Purpose: app shell. Ensures `UserSettings` exists, runs `JITManager.refresh()` on appear and on `scenePhase == .active`.
- Layout: `TabView` with `.tabViewStyle(.sidebarAdaptable)` (tab bar on iPhone, sidebar on iPad). Tabs: Library (`square.grid.2x2`), Running (`cpu`, badge = count of loading/running/paused instances), Settings (`gearshape`). Each tab root wraps its content in its own NavigationStack.
- Overlay: `InstanceSwitcherOverlay` presented over all tabs when toggled.

### 2. LibraryView (`Sources/Views/LibraryView.swift`) — first screen
- Purpose: answer "what can I run and is the engine ready?"
- Top: `EngineStatusCard` — JIT status badge (large), detection detail line (e.g. "CS_DEBUGGED not set — using interpreter"), active instance count, button "Re-check" (calls refresh). If any instance is running, a compact "Resume <AppName>" row opens it.
- Segmented filter: All / macOS / Windows. Search field (`.searchable`) on name.
- Grid: `LazyVGrid` adaptive min 140pt (iPhone ≈2 columns, iPad 4–6). `AppTileView`: 64pt icon (iconData or SF Symbol fallback: `macwindow` for macOS, `pc` for Windows), name (2 lines), platform chip, `CompatibilityBadge`. Tile shows a green dot when an instance of that app is live.
- Toolbar: `+` (Import) → presents `.fileImporter` (allowed types: `.applicationBundle`, `UTType(filenameExtension: "exe")`, `.zip`, `.folder`; multiple selection). JIT badge mini in leading toolbar slot.
- Actions: tap tile → push AppDetailView. Context menu: Launch, Show Details, Delete (confirmation dialog; removes files + model).
- Import flow: on pick → `ImportProgressSheet` (sheet, own NavigationStack) shows per-file rows: Copying → Extracting (zip) → Parsing → Analyzing → Done/Failed (reason). Done button dismisses; new apps appear in grid with a 0.3s fade.
- Empty state: large `square.and.arrow.down.on.square` symbol, title "No apps yet", body "Import a macOS .app bundle or Windows .exe from Files.", primary button "Import App".
- Loading: N/A (SwiftData @Query is synchronous); import progress in sheet.
- Error: import failures shown inline per file in the sheet with "Retry" per row.

### 3. ImportProgressSheet (`Sources/Views/ImportProgressSheet.swift`)
- Described above. Uses security-scoped URLs (`startAccessingSecurityScopedResource`). Zip containing an .app or .exe: extracts, finds first `.app` or `.exe`; none found → Failed "No .app or .exe found in archive". Not a valid Mach-O/PE → Failed "Unrecognized binary format".

### 4. AppDetailView (`Sources/Views/AppDetailView.swift`)
- Purpose: inspect binary and launch.
- Header: 96pt icon, name, version, bundle id (macOS), `CompatibilityBadge` large with one-line explanation ("38 of 40 dependencies resolved by shims").
- Primary button "Launch" (disabled with reason text if rating == broken, JIT status `.unavailable`, or maxConcurrentInstances reached). Secondary "Open Container in Files" not included; instead secondary "Delete App" (destructive, at bottom).
- Sections (grouped List, `.insetGrouped`):
  - Binary: Format, Architecture, Entry point (SF Mono), File size, Date added, Last launched.
  - Load Commands / Sections: re-parsed on appear via `BinaryAnalyzer` (async, shows ProgressView row while parsing; error row with Retry). Rows: name (`__TEXT`, `.text`), vmaddr, size, protections (SF Mono).
  - Dependencies: each dylib/DLL with status icon — `checkmark.circle.fill` (shim) / `exclamationmark.triangle.fill` (unresolved). For Windows, tap a DLL row expands imported function count.
  - Compatibility Flags: toggles for each `CompatibilityFlag`, stored in `compatibilityFlags`.
  - Recent Instances: last 5 instances (status, started, duration, lastFault). Tap a live one → opens instance.
- Launch action: `AppInstanceManager.launch(app:)` creates AppInstance(loading); on iPad (`supportsMultipleWindows`) calls `openWindow(id: "instance", value: instance.id)`; on iPhone presents `AppInstanceView` as fullScreenCover.

### 5. RunningView (`Sources/Views/RunningView.swift`)
- Purpose: monitor live instances.
- Header summary: total memory used / device budget (`os_proc_available_memory()` + used), Execution mode badge.
- List rows (`InstanceRowView`): icon, app name, status pill, mode (JIT/Interpreter), memory bar (usage vs limit), uptime, instructions executed (formatted, e.g. "1.2 B"). Swipe actions: Stop (destructive), Pause/Resume.
- Tap row → open instance (window on iPad, fullScreenCover on iPhone).
- Section "Recently Ended": stopped/crashed instances with lastFault in caption; swipe to delete; "Clear All" toolbar button.
- Empty state: `cpu` symbol, "Nothing running", button "Go to Library" (switches selected tab).

### 6. AppInstanceView (`Sources/Views/AppInstanceView.swift`)
- Purpose: the running app's surface.
- Layout: top bar (custom, compact): app icon + name, status pill, mode badge, memory readout; buttons Pause/Resume (`pause.fill`/`play.fill`), Stop (`stop.fill`, confirmation), Switcher (`square.on.square`, iPhone only — opens InstanceSwitcherOverlay), Close (iPhone: dismiss cover, instance keeps running; iPad: window close keeps instance running).
- Main area: `FramebufferView` (UIViewRepresentable wrapping MTKView) rendering the instance's guest window content produced by CocoaAPIShim / gdi32 / DirectXMetalBridge; aspect-fit, black letterbox. Touch → mouse events (tap = left click, two-finger tap = right click, drag = move with button down); hardware keyboard via `.onKeyPress` forwarded to guest.
- Bottom drawer (collapsible, default collapsed, drag handle): Console — monospaced log of ExecutionEvents (API calls when verbose flag on, faults in red), auto-scroll, "Copy Log" button.
- States: loading (ProgressView + step text: "Mapping segments…", "Resolving imports…", "Starting wineserver thread…"); running; paused (framebuffer dimmed with `pause.circle` overlay); crashed (overlay card: `exclamationmark.octagon`, lastFault text in SF Mono, buttons "Relaunch" and "Show Console"); stopped (overlay "Instance ended" with "Relaunch").
- On appear on iPad stores `windowSceneID` on the AppInstance; if instanceID is nil or not found, shows "Instance not found" with Close.

### 7. InstanceSwitcherOverlay (`Sources/Views/InstanceSwitcherOverlay.swift`)
- Purpose: fast switching among live instances. Triggered from Running tab toolbar button, instance top bar, and keyboard shortcut ⌘` (`.keyboardShortcut`).
- Layout: dimmed background (black 60%), horizontal scroll of cards (220×160pt): framebuffer snapshot (last frame as UIImage), app name, status, memory. Tap → open that instance; X on card → stop. Tap outside → dismiss. Empty: "No running instances".

### 8. SettingsView (`Sources/Views/SettingsView.swift`)
- Grouped List sections:
  - Execution: JIT status row (badge + detail), Picker JIT Mode (Automatic / Force Interpreter), Toggle Interpreter Fallback (disabling while JIT unavailable shows footer warning "Apps cannot launch without JIT or interpreter"), "Re-check JIT" button. Footer explains StikJIT activation on iOS 17.4+ and that iOS 26/27 Universal JIT is not yet available.
  - Interpreter: Stepper Block Cache (MB), Toggle Trace Logging.
  - Memory: Stepper Per-instance limit (MB), Stepper Max concurrent instances; footer shows device available memory and that increased-memory-limit entitlement is active.
  - Windows: Picker Reported Windows version, Toggle DirectX → Metal.
  - Default Compatibility Flags: toggles (applied to newly imported apps).
  - Storage: total library size, "Clear instance containers" (confirmation; deletes Containers/ for apps with no live instance).
  - About: version, build, "Sideload build — entitlements: get-task-allow, increased-memory-limit".
- Changes save immediately to UserSettings; JIT mode change triggers `JITManager.refresh()`.

</screens>

<navigation>
- No authentication; app opens directly into RootView. No unauthenticated flow.
- RootView: TabView (sidebarAdaptable). Tabs: Library, Running, Settings — each tab root owns one NavigationStack.
- Library stack: LibraryView → (tap tile) push AppDetailView (slide from right; back pops).
- Running stack: RunningView only (rows open instances, no push).
- Settings stack: SettingsView only.
- Sheets: ImportProgressSheet (own NavigationStack, presented from LibraryView after fileImporter returns).
- Instance presentation:
  - iPad / multi-window capable: `openWindow(id: "instance", value: UUID)` opens a separate scene running AppInstanceView (no NavigationStack needed; it has no pushes). Reopening an already-open instance's window brings it forward (SwiftUI dedupes by value).
  - iPhone: `.fullScreenCover(item:)` from RootView driven by `AppInstanceManager.presentedInstanceID`; slides up, dismiss slides down.
- InstanceSwitcherOverlay: ZStack overlay on RootView (and inside AppInstanceView on iPhone), fade + scale 0.95→1.
- Every tab and entry leads to a fully implemented screen; no placeholders.
</navigation>

<design_direction>
- **Audience and moment**: tinkerers and power users who sideload emulators; sessions at a desk with an iPad + keyboard or quick checks on iPhone. Feeling: precise, technical, trustworthy — a pro tool, like a debugger, not a toy.
- **First screen**: Library with the Engine Status card on top (is JIT active? what's running?) and the app grid below. First-time user sees the status card plus the empty state's "Import App" → picks a file → watches analysis → sees the tile with its rating → taps Launch.
- **References**: UTM (VM library grid, technical detail density), Xcode Organizer / Instruments (dark pro surfaces, monospaced data), ProtonDB / Steam Deck compatibility (tiered medal ratings).
- **Appearance**: dark only (`.preferredColorScheme(.dark)` on both scenes).
- **Palette** (Theme.swift):
  - background `#0C0E11`
  - surface `#161A1F`; surfaceElevated `#1F242B`; hairline `#2A3038`
  - textPrimary `#E6E9ED`; textSecondary `#8C96A3`
  - brand (signal teal) `#2EC4B6` — primary buttons, selected tab, JIT active
  - accent (amber) `#F2A93B` — interpreter fallback, warnings
  - semantic error `#F25C54` (unavailable, crashed, unresolved)
  - Rating colours: platinum `#C9D3DD`, gold `#E3B341`, silver `#9AA5B1`, bronze `#C2793F`, broken `#F25C54`
- **Typography**: SF Pro for UI; SF Mono (`.monospaced()`) for addresses, sizes, logs, load commands. Scale: display 34 bold, title 22 semibold, headline 17 semibold, body 17 regular, caption 12 medium (secondary colour). All via Dynamic Type text styles.
- **Shape and depth**: radii — tiles/cards 14, buttons 10, pills/badges capsule. Flat surfaces with 1pt hairline borders; no shadows, no glass, no gradients.
- **Imagery**: none beyond app icons extracted from bundles and SF Symbols.
- **Components**:
  - Primary button: brand fill, `#0C0E11` label, 50pt height, full width in detail views; pressed scale 0.97 + opacity 0.85.
  - Secondary button: surfaceElevated fill, hairline border, textPrimary label. Destructive: error-colored text on surfaceElevated.
  - JITStatusBadge: capsule with dot + text — Active: teal "JIT"; Interpreter: amber "Interpreter"; Unavailable: red "No JIT". VoiceOver: "Execution mode: Interpreter fallback".
  - CompatibilityBadge: capsule, rating colour at 20% background with full-colour text + `medal.fill` symbol (`xmark.octagon.fill` for broken).
  - Status pill: loading (secondary + spinner), running (teal), paused (amber), crashed (red), stopped (secondary).
  - List rows: surface background, 44pt+ height, SF Mono trailing values.
  - Inputs: native steppers/pickers/toggles tinted brand.
  - Empty states: 48pt symbol in textSecondary, title headline, body secondary, one primary button. Loading: ProgressView tinted brand with caption. Error: red symbol, message, "Retry" secondary button.
- **Theme file**: `Sources/Theme/Theme.swift` defines `Theme.Colors`, `Theme.Fonts`, `Theme.Spacing` (4, 8, 16, 24, 32), `Theme.Radius`, `PrimaryButtonStyle`, `SecondaryButtonStyle`, and shared `JITStatusBadge`, `CompatibilityBadge`, `StatusPill`, `EmptyStateView`, `ErrorStateView`. Views use only these.
</design_direction>

<animation_and_motion>
- Tab and push transitions: system default.
- Buttons: scale 0.97 press response (spring 0.2s).
- JIT badge: cross-fade when status changes; success haptic (`.sensoryFeedback(.success)`) only when status changes to active after Re-check.
- Import: rows animate state changes; new tiles fade in.
- Instance crash: `.sensoryFeedback(.error)` once; overlay fades in.
- Switcher: fade + scale. Memory bars animate width changes (0.3s).
- Respect Reduce Motion: replace scale/slide with opacity.
</animation_and_motion>

## Accessibility
- All icon buttons have labels ("Pause instance", "Stop instance", "Open instance switcher").
- Tiles: combined label "<name>, <platform>, compatibility <rating>, running".
- Contrast verified ≥4.5:1 on background/surface; touch targets ≥44pt; Dynamic Type supported (grid min tile width grows at accessibility sizes).