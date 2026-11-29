import SwiftUI

struct StatusPill: View {
    let status: InstanceStatus

    var body: some View {
        HStack(spacing: 4) {
            if status == .loading {
                ProgressView()
                    .controlSize(.mini)
                    .tint(status.color)
            } else {
                Circle()
                    .fill(status.color)
                    .frame(width: 6, height: 6)
            }
            Text(status.rawValue.capitalized)
                .font(.caption2.weight(.medium))
                .foregroundStyle(status.color)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(status.color.opacity(0.15)))
    }
}
