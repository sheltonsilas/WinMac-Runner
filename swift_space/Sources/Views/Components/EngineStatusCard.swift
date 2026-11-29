import SwiftUI

struct EngineStatusCard: View {
    let jitStatus: JITStatus
    let detectionDetail: String
    let liveCount: Int
    let onRecheck: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack {
                JITStatusBadge(status: jitStatus, large: true)
                Spacer()
                if liveCount > 0 {
                    HStack(spacing: 4) {
                        Image(systemName: "cpu")
                        Text("\(liveCount) running")
                    }
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.brand)
                }
            }
            Text(detectionDetail)
                .font(.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
                .lineLimit(2)
            Button(action: onRecheck) {
                Label("Re-check", systemImage: "arrow.clockwise")
                    .font(.caption.weight(.medium))
            }
            .tint(Theme.Colors.brand)
        }
        .padding(Theme.Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.card)
                .fill(Theme.Colors.surface)
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).stroke(Theme.Colors.hairline, lineWidth: 1))
        )
    }
}
