import SwiftUI
import SwiftData

struct AppDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let app: InstalledApp
    let jitManager: JITManager
    let instanceManager: AppInstanceManager
    @State private var report: AnalysisReport?
    @State private var isAnalyzing = false
    @State private var analysisError: String?
    @State private var showDeleteConfirm = false
    @State private var compatFlags: [CompatibilityFlag] = []

    private var canLaunch: Bool {
        app.compatibilityRating != .broken && jitManager.status != .unavailable
    }

    var body: some View {
        List {
            // Header
            Section {
                VStack(spacing: Theme.Spacing.md) {
                    if let data = app.iconData, let img = UIImage(data: data) {
                        Image(uiImage: img)
                            .resizable()
                            .frame(width: 96, height: 96)
                            .clipShape(RoundedRectangle(cornerRadius: 20))
                    } else {
                        Image(systemName: app.platform.icon)
                            .font(.system(size: 48))
                            .foregroundStyle(Theme.Colors.textSecondary)
                            .frame(width: 96, height: 96)
                            .background(Theme.Colors.surfaceElevated)
                            .clipShape(RoundedRectangle(cornerRadius: 20))
                    }
                    Text(app.name)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(Theme.Colors.textPrimary)
                    if let v = app.version {
                        Text("Version \(v)")
                            .font(.subheadline)
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                    if let bid = app.bundleIdentifier {
                        Text(bid)
                            .font(.caption.monospaced())
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                    CompatibilityBadge(rating: app.compatibilityRating, large: true)
                    if app.dependencyCount > 0 {
                        Text("\(app.dependencyCount - app.unresolvedDependencyCount) of \(app.dependencyCount) dependencies resolved")
                            .font(.caption)
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }

            // Launch button
            Section {
                Button(action: launchApp) {
                    Text("Launch")
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!canLaunch)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))

                if !canLaunch {
                    if app.compatibilityRating == .broken {
                        Text("Binary is incompatible (unsupported architecture or no entry point)")
                            .font(.caption)
                            .foregroundStyle(Theme.Colors.error)
                    } else if jitManager.status == .unavailable {
                        Text("Neither JIT nor interpreter is available")
                            .font(.caption)
                            .foregroundStyle(Theme.Colors.error)
                    }
                }
            }

            // Binary Info
            Section("Binary") {
                detailRow("Format", app.binaryFormat)
                detailRow("Architecture", app.architecture)
                detailRow("Entry Point", app.entryPoint, mono: true)
                detailRow("File Size", app.fileSizeFormatted)
                detailRow("Added", app.dateAdded.formatted(date: .abbreviated, time: .shortened))
                if let last = app.lastLaunched {
                    detailRow("Last Launched", last.formatted(date: .abbreviated, time: .shortened))
                }
            }
            .listRowBackground(Theme.Colors.surface)

            // Segments
            if let report {
                Section("Sections") {
                    ForEach(report.segments, id: \.name) { seg in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(seg.name)
                                .font(.subheadline.weight(.medium).monospaced())
                                .foregroundStyle(Theme.Colors.textPrimary)
                            HStack {
                                Text("0x\(String(seg.virtualAddress, radix: 16))")
                                    .font(.caption.monospaced())
                                Spacer()
                                Text(ByteCountFormatter.string(fromByteCount: Int64(seg.virtualSize), countStyle: .file))
                                    .font(.caption.monospaced())
                                Text(seg.protections)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(Theme.Colors.textSecondary)
                            }
                            .foregroundStyle(Theme.Colors.textSecondary)
                        }
                    }
                }
                .listRowBackground(Theme.Colors.surface)

                Section("Dependencies") {
                    ForEach(report.dependencies) { dep in
                        HStack {
                            Image(systemName: dep.resolved ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .foregroundStyle(dep.resolved ? Theme.Colors.brand : Theme.Colors.error)
                                .font(.caption)
                            Text(dep.name)
                                .font(.caption.monospaced())
                                .foregroundStyle(Theme.Colors.textPrimary)
                                .lineLimit(1)
                            Spacer()
                            if !dep.importedFunctions.isEmpty {
                                Text("\(dep.importedFunctions.count) funcs")
                                    .font(.caption2)
                                    .foregroundStyle(Theme.Colors.textSecondary)
                            }
                        }
                    }
                }
                .listRowBackground(Theme.Colors.surface)
            } else if isAnalyzing {
                Section("Analysis") {
                    HStack {
                        ProgressView().tint(Theme.Colors.brand)
                        Text("Analyzing binary...")
                            .font(.subheadline)
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                }
                .listRowBackground(Theme.Colors.surface)
            } else if let err = analysisError {
                Section("Analysis") {
                    VStack(alignment: .leading) {
                        Label(err, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(Theme.Colors.error)
                        Button("Retry") { Task { await runAnalysis() } }
                            .buttonStyle(SecondaryButtonStyle())
                    }
                }
                .listRowBackground(Theme.Colors.surface)
            }

            // Compatibility Flags
            Section("Compatibility Flags") {
                ForEach(CompatibilityFlag.allCases) { flag in
                    Toggle(flag.label, isOn: Binding(
                        get: { compatFlags.contains(flag) },
                        set: { on in
                            if on { compatFlags.append(flag) }
                            else { compatFlags.removeAll { $0 == flag } }
                            app.compatibilityFlags = compatFlags
                            try? context.save()
                        }
                    ))
                    .tint(Theme.Colors.brand)
                    .font(.subheadline)
                }
            }
            .listRowBackground(Theme.Colors.surface)

            // Recent Instances
            if !app.instances.isEmpty {
                Section("Recent Instances") {
                    ForEach(app.instances.suffix(5)) { inst in
                        HStack {
                            StatusPill(status: inst.status)
                            Text(inst.startedAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption)
                                .foregroundStyle(Theme.Colors.textSecondary)
                            Spacer()
                            Text(inst.uptimeFormatted)
                                .font(.caption.monospaced())
                                .foregroundStyle(Theme.Colors.textSecondary)
                        }
                        if let fault = inst.lastFault {
                            Text(fault)
                                .font(.caption2.monospaced())
                                .foregroundStyle(Theme.Colors.error)
                        }
                    }
                }
                .listRowBackground(Theme.Colors.surface)
            }

            // Delete
            Section {
                Button(role: .destructive) {
                    showDeleteConfirm = true
                } label: {
                    Text("Delete App")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryButtonStyle(isDestructive: true))
                .listRowBackground(Color.clear)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.Colors.background)
        .onAppear {
            compatFlags = app.compatibilityFlags
            Task { await runAnalysis() }
        }
        .alert("Delete \(app.name)?", isPresented: $showDeleteConfirm) {
            Button("Delete", role: .destructive) {
                try? FileManager.default.removeItem(at: app.libraryURL)
                context.delete(app)
                try? context.save()
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func detailRow(_ label: String, _ value: String, mono: Bool = false) -> some View {
        HStack {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(Theme.Colors.textSecondary)
            Spacer()
            Text(value)
                .font(mono ? .caption.monospaced() : .subheadline)
                .foregroundStyle(Theme.Colors.textPrimary)
        }
    }

    private func launchApp() {
        let settings = UserSettings.fetchOrCreate(context: context)
        if let instance = instanceManager.launch(app: app, settings: settings, context: context) {
            instanceManager.presentedInstanceID = instance.id
        }
    }

    private func runAnalysis() async {
        isAnalyzing = true
        analysisError = nil
        do {
            report = try await BinaryAnalyzer().analyze(url: app.executableURL)
        } catch {
            analysisError = error.localizedDescription
        }
        isAnalyzing = false
    }
}
