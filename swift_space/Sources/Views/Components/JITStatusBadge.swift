import SwiftUI

struct JITStatusBadge: View {
    let status: JITStatus
    var large = false

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(status.color)
                .frame(width: large ? 10 : 7, height: large ? 10 : 7)
            Text(status.label)
                .font(large ? .subheadline.weight(.semibold) : .caption.weight(.medium))
                .foregroundStyle(status.color)
        }
        .padding(.horizontal, large ? 14 : 10)
        .padding(.vertical, large ? 8 : 5)
        .background(Capsule().fill(status.color.opacity(0.15)))
        .accessibilityLabel("Execution mode: \(status.label)")
    }
}
