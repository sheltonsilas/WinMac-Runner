import SwiftUI
import SwiftData

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @State private var settings: UserSettings?
    let jitManager: JITManager

    var body: some View {
        List {
            if let settings {
                // JIT Section
                Section {
                    Picker("Execution Mode", selection: Binding(
                        get: { settings.jitMode },
                        set: { newValue in
                            settings.jitMode = newValue
                            save()
                            jitManager.refresh(mode: newValue)
                        }
                    )) {
                        ForEach(JITMode.allCases, id: \.self) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }

                    HStack {
                        Text("JIT Status")
                        Spacer()
                        JITStatusBadge(status: jitManager.status)
                    }

                    Text(jitManager.detectionDetail)
                        .font(.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                } header: {
                    Label("JIT Engine", systemImage: "bolt.fill")
                }
                .listRowBackground(Theme.Colors.surface)

                // Interpreter Section
                Section {
                    Toggle("Interpreter Fallback", isOn: Binding(
                        get: { settings.interpreterEnabled },
                        set: { settings.interpreterEnabled = $0; save() }
                    ))
                    .tint(Theme.Colors.brand)

                    HStack {
                        Text("Block Cache")
                        Spacer()
                        Text("\(settings.interpreterBlockCacheMB) MB")
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                    Slider(value: Binding(
                        get: { Double(settings.interpreterBlockCacheMB) },
                        set: { settings.interpreterBlockCacheMB = Int($0); save() }
                    ), in: 16...256, step: 16)
                    .tint(Theme.Colors.brand)

                    Toggle("Trace Logging", isOn: Binding(
                        get: { settings.traceLogging },
                        set: { settings.traceLogging = $0; save() }
                    ))
                    .tint(Theme.Colors.brand)
                } header: {
                    Label("Interpreter", systemImage: "terminal.fill")
                }
                .listRowBackground(Theme.Colors.surface)

                // macOS Layer
                Section {
                    HStack {
                        Text("Cocoa API Shims")
                        Spacer()
                        Text("\(CocoaAPIShim.shared.shimTable.count) registered")
                            .font(.caption)
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                    HStack {
                        Text("Shimmed Frameworks")
                        Spacer()
                        Text("70+ system frameworks")
                            .font(.caption)
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                } header: {
                    Label("macOS Layer", systemImage: "macwindow")
                }
                .listRowBackground(Theme.Colors.surface)

                // Windows Layer
                Section {
                    Picker("Windows Version", selection: Binding(
                        get: { settings.windowsVersionReported },
                        set: { settings.windowsVersionReported = $0; save() }
                    )) {
                        Text("Windows 7").tag("Windows 7")
                        Text("Windows 10").tag("Windows 10")
                        Text("Windows 11").tag("Windows 11")
                    }

                    Toggle("DirectX → Metal", isOn: Binding(
                        get: { settings.directXEnabled },
                        set: { settings.directXEnabled = $0; save() }
                    ))
                    .tint(Theme.Colors.brand)

                    HStack {
                        Text("Wine API Bridges")
                        Spacer()
                        Text("\(WineAPIBridge.shared.totalAPIs) APIs")
                            .font(.caption)
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                } header: {
                    Label("Windows Layer", systemImage: "pc")
                }
                .listRowBackground(Theme.Colors.surface)

                // Instances
                Section {
                    HStack {
                        Text("Memory per Instance")
                        Spacer()
                        Text("\(settings.perInstanceMemoryMB) MB")
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                    Slider(value: Binding(
                        get: { Double(settings.perInstanceMemoryMB) },
                        set: { settings.perInstanceMemoryMB = Int($0); save() }
                    ), in: 256...4096, step: 256)
                    .tint(Theme.Colors.brand)

                    Stepper("Max Concurrent: \(settings.maxConcurrentInstances)", value: Binding(
                        get: { settings.maxConcurrentInstances },
                        set: { settings.maxConcurrentInstances = $0; save() }
                    ), in: 1...8)
                } header: {
                    Label("Instances", systemImage: "square.stack.3d.up")
                }
                .listRowBackground(Theme.Colors.surface)

                // Default Flags
                Section {
                    ForEach(CompatibilityFlag.allCases) { flag in
                        Toggle(flag.label, isOn: Binding(
                            get: { settings.defaultCompatibilityFlags.contains(flag) },
                            set: { on in
                                var flags = settings.defaultCompatibilityFlags
                                if on { flags.append(flag) } else { flags.removeAll { $0 == flag } }
                                settings.defaultCompatibilityFlags = flags
                                save()
                            }
                        ))
                        .tint(Theme.Colors.brand)
                        .font(.subheadline)
                    }
                } header: {
                    Label("Default Compatibility Flags", systemImage: "flag")
                }
                .listRowBackground(Theme.Colors.surface)

                // About
                Section {
                    HStack {
                        Text("Version")
                        Spacer()
                        Text("1.0.0")
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                    HStack {
                        Text("License")
                        Spacer()
                        Text("GPL-3.0")
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                    HStack {
                        Text("Engine")
                        Spacer()
                        Text("x86_64 Interpreter + JIT")
                            .font(.caption)
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                } header: {
                    Label("About", systemImage: "info.circle")
                }
                .listRowBackground(Theme.Colors.surface)
            } else {
                ProgressView()
                    .listRowBackground(Color.clear)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.Colors.background)
        .navigationTitle("Settings")
        .onAppear {
            settings = UserSettings.fetchOrCreate(context: context)
        }
    }

    private func save() {
        try? context.save()
    }
}
