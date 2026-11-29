import SwiftUI

struct CompatibilityBadge: View {
    let rating: CompatibilityRating
    var large = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: rating.icon)
                .font(large ? .subheadline : .caption2)
            Text(rating.label)
                .font(large ? .subheadline.weight(.semibold) : .caption2.weight(.medium))
        }
        .foregroundStyle(rating.color)
        .padding(.horizontal, large ? 12 : 8)
        .padding(.vertical, large ? 6 : 3)
        .background(Capsule().fill(rating.color.opacity(0.2)))
    }
}
