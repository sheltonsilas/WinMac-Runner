import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct LibraryView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \InstalledApp.dateAdded, order: .reverse) private var apps: [InstalledApp]
    @State private var searchText = ""
    @State private var platformFilter: PlatformFilter = .all
    @State private var showingImporter = false
    @State private var showingImportSheet = false
    @State private var importURLs: [URL] = []
    @State private var appToDelete: InstalledApp?

    let jitManager: JITManager
    let instanceManager: AppInstanceManager

    enum PlatformFilter: String, CaseIterable {
        case all = "All"
        case macOS = "macOS"
        case windows = "Windows"
    }

    private var filteredApps: [InstalledApp] {
        apps.filter { app in
            let matchesPlatform: Bool
            switch platformFilter {
            case .all: matchesPlatform = true
            case .macOS: matchesPlatform = app.platform == .macOS
            case .windows: matchesPlatform = app.platform == .windows
            }
            let matchesSearch = searchText.isEmpty || app.name.localizedCaseInsensitiveContains(searchText)
            return matchesPlatform && matchesSearch
        }
    }

    private let columns = [GridItem(.adaptive(minimum: 140), spacing: 12)]

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.md) {
                EngineStatusCard(
                    jitStatus: jitManager.status,
                    detectionDetail: jitManager.detectionDetail,
                    liveCount: instanceManager.liveInstanceCount,
                    onRecheck: { jitManager.refresh() }
                )
                .padding(.horizontal)

                Picker("Platform", selection: $platformFilter) {
                    ForEach(PlatformFilter.allCases, id: \.self) { f in
                        Text(f.rawValue).tag(f)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)

                if filteredApps.isEmpty {
                    EmptyStateView(
                        icon: "square.and.arrow.down.on.square",
                        title: "No apps yet",
                        message: "Import a macOS .app bundle or Windows .exe from Files.",
                        buttonTitle: "Import App",
                        action: { showingImporter = true }
                    )
                    .frame(minHeight: 300)
                } else {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(filteredApps) { app in
                            NavigationLink(value: app.id) {
                                AppCardView(
                                    app: app,
                                    isLive: instanceManager.runningEngines[app.instances.first(where: { $0.status == .running })?.id ?? UUID()] != nil
                                )
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button { launchApp(app) } label: {
                                    Label("Launch", systemImage: "play.fill")
                                }
                                Button(role: .destructive) { appToDelete = app } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .padding(.horizontal)
                }
            }
            .padding(.vertical)
        }
        .background(Theme.Colors.background)
        .searchable(text: $searchText, prompt: "Search apps")
        .navigationTitle("Library")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                JITStatusBadge(status: jitManager.status)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { showingImporter = true } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .navigationDestination(for: UUID.self) { appID in
            if let app = apps.first(where: { $0.id == appID }) {
                AppDetailView(app: app, jitManager: jitManager, instanceManager: instanceManager)
            }
        }
        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: [.applicationBundle, UTType(filenameExtension: "exe") ?? .data, .zip, .folder],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                importURLs = urls
                showingImportSheet = true
            }
        }
        .sheet(isPresented: $showingImportSheet) {
            NavigationStack {
                ImportProgressSheet(urls: importURLs)
            }
        }
        .alert("Delete App?", isPresented: Binding(get: { appToDelete != nil }, set: { if !$0 { appToDelete = nil } })) {
            Button("Delete", role: .destructive) {
                if let app = appToDelete {
                    deleteApp(app)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will remove \(appToDelete?.name ?? "") and all its data.")
        }
    }

    private func launchApp(_ app: InstalledApp) {
        let settings = UserSettings.fetchOrCreate(context: context)
        if let instance = instanceManager.launch(app: app, settings: settings, context: context) {
            instanceManager.presentedInstanceID = instance.id
        }
    }

    private func deleteApp(_ app: InstalledApp) {
        try? FileManager.default.removeItem(at: app.libraryURL)
        context.delete(app)
        try? context.save()
    }
}
