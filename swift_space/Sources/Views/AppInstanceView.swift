import SwiftUI
import SwiftData
import MetalKit

struct AppInstanceView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let instance: AppInstance
    let instanceManager: AppInstanceManager
    let jitManager: JITManager
    @State private var showStopConfirm = false

    var body: some View {
        VStack(spacing: 0) {
            // Canvas area
            ZStack {
                Rectangle()
                    .fill(Color.black)

                VStack(spacing: Theme.Spacing.md) {
                    Image(systemName: instance.app?.platform == .windows ? "pc" : "macwindow")
                        .font(.system(size: 48))
                        .foregroundStyle(Theme.Colors.textSecondary.opacity(0.4))

                    if instance.status == .loading {
                        ProgressView("Loading binary...")
                            .tint(Theme.Colors.brand)
                            .foregroundStyle(Theme.Colors.textSecondary)
                    } else if instance.status == .running {
                        Text("Running — \(instance.executionMode) mode")
                            .font(.subheadline)
                            .foregroundStyle(Theme.Colors.textSecondary)
                        Text("\(instance.instructionsFormatted) instructions")
                            .font(.caption.monospaced())
                            .foregroundStyle(Theme.Colors.textSecondary.opacity(0.7))
                    } else if instance.status == .crashed {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.title)
                            .foregroundStyle(Theme.Colors.error)
                        Text("Crashed")
                            .font(.headline)
                            .foregroundStyle(Theme.Colors.error)
                        if let fault = instance.lastFault {
                            Text(fault)
                                .font(.caption.monospaced())
                                .foregroundStyle(Theme.Colors.textSecondary)
                                .padding(.horizontal)
                        }
                    } else {
                        Text("Stopped")
                            .font(.subheadline)
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Status bar
            HStack(spacing: Theme.Spacing.md) {
                StatusPill(status: instance.status)

                Spacer()

                VStack(alignment: .trailing, spacing: 2) {
                    Text("Memory: \(instance.memoryFormatted) / \(instance.memoryLimitFormatted)")
                        .font(.caption2.monospaced())
                    ProgressView(value: instance.memoryFraction)
                        .tint(instance.memoryFraction > 0.8 ? Theme.Colors.error : Theme.Colors.brand)
                        .frame(width: 100)
                }
                .foregroundStyle(Theme.Colors.textSecondary)

                Text(instance.uptimeFormatted)
                    .font(.caption.monospaced())
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(Theme.Colors.surface)
        }
        .background(Theme.Colors.background)
        .navigationTitle(instance.app?.name ?? "Instance")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 12) {
                    JITStatusBadge(status: jitManager.status)

                    if instance.status == .running || instance.status == .loading {
                        Button { showStopConfirm = true } label: {
                            Image(systemName: "stop.fill")
                                .foregroundStyle(Theme.Colors.error)
                        }
                    }
                }
            }
        }
        .alert("Stop Instance?", isPresented: $showStopConfirm) {
            Button("Stop", role: .destructive) {
                instanceManager.stop(instanceID: instance.id, context: context)
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        }
    }
}
