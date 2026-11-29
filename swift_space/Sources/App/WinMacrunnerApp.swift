import SwiftUI
import SwiftData

@main
struct WinMacrunnerApp: App {
    var body: some Scene {
        WindowGroup {
            AppBootstrap()
                .preferredColorScheme(.dark)
        }
        .modelContainer(for: [InstalledApp.self, AppInstance.self, UserSettings.self])
    }
}

private struct AppBootstrap: View {
    @Environment(\.modelContext) private var context
    @State private var jitManager = JITManager.shared
    @State private var instanceManager = AppInstanceManager.shared
    @State private var booted = false

    var body: some View {
        RootView(jitManager: jitManager, instanceManager: instanceManager)
            .onAppear {
                guard !booted else { return }
                booted = true
                let settings = UserSettings.fetchOrCreate(context: context)
                jitManager.refresh(mode: settings.jitMode)
                instanceManager.cleanupStaleInstances(context: context)
            }
    }
}
