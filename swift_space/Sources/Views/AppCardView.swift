import SwiftUI
import SwiftData

struct AppCardView: View {
    let app: InstalledApp
    let isLive: Bool

    var body: some View {
        VStack(spacing: Theme.Spacing.sm) {
            ZStack(alignment: .topTrailing) {
                if let data = app.iconData, let uiImage = UIImage(data: data) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 56, height: 56)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                } else {
                    Image(systemName: app.platform.icon)
                        .font(.system(size: 32))
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .frame(width: 56, height: 56)
                        .background(Theme.Colors.surfaceElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                if isLive {
                    Circle()
                        .fill(Theme.Colors.brand)
                        .frame(width: 10, height: 10)
                        .offset(x: 2, y: -2)
                }
            }
            Text(app.name)
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.Colors.textPrimary)
                .lineLimit(2)
                .multilineTextAlignment(.center)
            HStack(spacing: 4) {
                Text(app.platform.label)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Theme.Colors.surfaceElevated))
            }
            CompatibilityBadge(rating: app.compatibilityRating)
        }
        .frame(maxWidth: .infinity)
        .padding(Theme.Spacing.sm)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.card)
                .fill(Theme.Colors.surface)
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).stroke(Theme.Colors.hairline, lineWidth: 1))
        )
        .accessibilityLabel("\(app.name), \(app.platform.label), compatibility \(app.compatibilityRating.label)\(isLive ? ", running" : "")")
    }
}
