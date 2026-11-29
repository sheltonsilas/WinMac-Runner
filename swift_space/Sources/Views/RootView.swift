import SwiftUI
import SwiftData

struct RootView: View {
    let jitManager: JITManager
    let instanceManager: AppInstanceManager

    var body: some View {
        TabView {
            Tab("Library", systemImage: "square.grid.2x2.fill") {
                NavigationStack {
                    LibraryView(jitManager: jitManager, instanceManager: instanceManager)
                }
            }
            Tab("Running", systemImage: "play.circle.fill") {
                NavigationStack {
                    RunningAppsView(instanceManager: instanceManager, jitManager: jitManager)
                }
            }
            Tab("Settings", systemImage: "gearshape.fill") {
                NavigationStack {
                    SettingsView(jitManager: jitManager)
                }
            }
        }
        .tint(Theme.Colors.brand)
    }
}
