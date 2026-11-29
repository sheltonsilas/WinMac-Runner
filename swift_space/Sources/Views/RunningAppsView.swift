import SwiftUI
import SwiftData

struct RunningAppsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \AppInstance.startedAt, order: .reverse)
    private var instances: [AppInstance]
    let instanceManager: AppInstanceManager
    let jitManager: JITManager

    private var activeInstances: [AppInstance] {
        return instances.filter { instance in
            switch instance.status {
            case .loading, .running, .paused:
                return true
            case .crashed, .stopped:
                return false
            }
        }
    }

    init(instanceManager: AppInstanceManager, jitManager: JITManager) {
        self.instanceManager = instanceManager
        self.jitManager = jitManager
    }

    var body: some View {
        Group {
            if activeInstances.isEmpty {
                EmptyStateView(
                    icon: "cpu",
                    title: "No Running Apps",
                    message: "Launch an app from your Library to see it here."
                )
            } else {
                List {
                    ForEach(activeInstances) { instance in
                        NavigationLink(value: instance.id) {
                            RunningInstanceRow(instance: instance)
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                .navigationDestination(for: UUID.self) { instanceID in
                    if let instance = activeInstances.first(where: { $0.id == instanceID }) {
                        AppInstanceView(instance: instance, instanceManager: instanceManager, jitManager: jitManager)
                    }
                }
            }
        }
        .background(Theme.Colors.background)
        .navigationTitle("Running")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                JITStatusBadge(status: jitManager.status)
            }
            if !activeInstances.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Stop All") {
                        for inst in activeInstances {
                            instanceManager.stop(instanceID: inst.id, context: context)
                        }
                    }
                    .foregroundStyle(Theme.Colors.error)
                }
            }
        }
    }
}

struct RunningInstanceRow: View {
    let instance: AppInstance

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: instance.app?.platform.icon ?? "questionmark.app")
                .font(.title2)
                .foregroundStyle(Theme.Colors.brand)
                .frame(width: 40, height: 40)
                .background(Theme.Colors.surfaceElevated)
                .clipShape(RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 4) {
                Text(instance.app?.name ?? "Unknown")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.Colors.textPrimary)
                HStack(spacing: 8) {
                    StatusPill(status: instance.status)
                    Text(instance.executionMode)
                        .font(.caption2)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 4) {
                Text(instance.memoryFormatted)
                    .font(.caption.monospaced())
                    .foregroundStyle(Theme.Colors.textPrimary)
                Text(instance.uptimeFormatted)
                    .font(.caption2)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
        }
        .padding(.vertical, 4)
        .listRowBackground(Theme.Colors.surface)
    }
}
