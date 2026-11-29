import SwiftUI
import SwiftData
import os.log

struct ImportFileStatus: Identifiable {
    let id = UUID()
    let url: URL
    var state: ImportState = .copying
    var errorMessage: String?

    enum ImportState: String {
        case copying = "Copying"
        case parsing = "Parsing"
        case analyzing = "Analyzing"
        case done = "Done"
        case failed = "Failed"
    }
}

struct ImportProgressSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let urls: [URL]
    @State private var items: [ImportFileStatus] = []
    @State private var isDone = false
    private let logger = Logger(subsystem: "WinMacrunner", category: "Import")
    private let analyzer = BinaryAnalyzer()
    private let bundleParser = MacOSAppBundle()

    var body: some View {
        List {
            ForEach($items) { $item in
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.url.lastPathComponent)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Theme.Colors.textPrimary)
                        if let err = item.errorMessage {
                            Text(err)
                                .font(.caption)
                                .foregroundStyle(Theme.Colors.error)
                        }
                    }
                    Spacer()
                    statusView(item.state)
                }
                .listRowBackground(Theme.Colors.surface)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.Colors.background)
        .navigationTitle("Importing")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if isDone {
                    Button("Done") { dismiss() }
                }
            }
            ToolbarItem(placement: .cancellationAction) {
                if !isDone {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .task {
            items = urls.map { ImportFileStatus(url: $0) }
            await importAll()
        }
    }

    @ViewBuilder
    private func statusView(_ state: ImportFileStatus.ImportState) -> some View {
        switch state {
        case .copying, .parsing, .analyzing:
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text(state.rawValue)
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
        case .done:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Theme.Colors.brand)
        case .failed:
            Image(systemName: "xmark.circle.fill")
                .foregroundStyle(Theme.Colors.error)
        }
    }

    private func importAll() async {
        for i in items.indices {
            let url = items[i].url
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }

            do {
                // Step 1: Copy
                items[i].state = .copying
                let appID = UUID()
                let libBase = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
                let destDir = libBase.appendingPathComponent("Library/\(appID.uuidString)")
                try FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)

                let destURL: URL
                if url.pathExtension.lowercased() == "app" || url.hasDirectoryPath {
                    let name = url.lastPathComponent
                    destURL = destDir.appendingPathComponent(name)
                    try FileManager.default.copyItem(at: url, to: destURL)
                } else {
                    destURL = destDir.appendingPathComponent(url.lastPathComponent)
                    try FileManager.default.copyItem(at: url, to: destURL)
                }

                // Step 2: Parse
                items[i].state = .parsing
                let isAppBundle = destURL.pathExtension.lowercased() == "app"
                let executableURL: URL
                var bundleInfo: AppBundleInfo?

                if isAppBundle {
                    bundleInfo = bundleParser.parse(appBundleURL: destURL)
                    if let execName = bundleInfo?.executableName {
                        let macOS = destURL.appendingPathComponent("Contents/MacOS/\(execName)")
                        let flat = destURL.appendingPathComponent(execName)
                        executableURL = FileManager.default.fileExists(atPath: macOS.path) ? macOS : flat
                    } else {
                        throw ImportError.noBinary
                    }
                } else {
                    executableURL = destURL
                }

                // Step 3: Analyze
                items[i].state = .analyzing
                let report = try await analyzer.analyze(url: executableURL)
                let relPath = executableURL.path.replacingOccurrences(of: destDir.path + "/", with: "")

                let platform: AppPlatform = (report.format == .machO64 || report.format == .machOFat) ? .macOS : .windows
                let name = bundleInfo?.name ?? url.deletingPathExtension().lastPathComponent

                let installed = InstalledApp(
                    name: name,
                    platform: platform,
                    architecture: report.architecture,
                    binaryFormat: report.format.label,
                    relativePath: relPath,
                    entryPoint: String(format: "0x%llX", report.entryPoint),
                    fileSize: report.fileSize,
                    dependencyCount: report.dependencies.count,
                    unresolvedDependencyCount: report.dependencies.filter { !$0.resolved }.count,
                    compatibilityRating: report.compatibilityRating
                )
                installed.id = appID
                installed.bundleIdentifier = bundleInfo?.bundleIdentifier
                installed.version = bundleInfo?.version
                installed.iconData = bundleInfo?.iconData

                // Apply default flags from settings
                let settings = UserSettings.fetchOrCreate(context: context)
                installed.compatibilityFlags = settings.defaultCompatibilityFlags

                context.insert(installed)
                try context.save()

                items[i].state = .done
            } catch {
                items[i].state = .failed
                items[i].errorMessage = error.localizedDescription
            }
        }
        isDone = true
    }
}

enum ImportError: Error, LocalizedError {
    case noBinary
    case unsupportedFormat
    var errorDescription: String? {
        switch self {
        case .noBinary: return "No executable found in bundle"
        case .unsupportedFormat: return "Unrecognized binary format"
        }
    }
}
