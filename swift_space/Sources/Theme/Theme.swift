import SwiftUI

enum Theme {
    enum Colors {
        static let background = Color(red: 0.047, green: 0.055, blue: 0.067)
        static let surface = Color(red: 0.086, green: 0.102, blue: 0.122)
        static let surfaceElevated = Color(red: 0.122, green: 0.141, blue: 0.169)
        static let hairline = Color(red: 0.165, green: 0.188, blue: 0.220)
        static let textPrimary = Color(red: 0.902, green: 0.914, blue: 0.929)
        static let textSecondary = Color(red: 0.549, green: 0.588, blue: 0.639)
        static let brand = Color(red: 0.180, green: 0.769, blue: 0.714)
        static let accent = Color(red: 0.949, green: 0.663, blue: 0.231)
        static let error = Color(red: 0.949, green: 0.361, blue: 0.329)
        static let platinum = Color(red: 0.788, green: 0.827, blue: 0.867)
        static let gold = Color(red: 0.890, green: 0.702, blue: 0.255)
        static let silver = Color(red: 0.604, green: 0.647, blue: 0.694)
        static let bronze = Color(red: 0.761, green: 0.475, blue: 0.247)
        static let broken = Color(red: 0.949, green: 0.361, blue: 0.329)
    }
    enum Spacing {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 16
        static let lg: CGFloat = 24
        static let xl: CGFloat = 32
    }
    enum Radius {
        static let card: CGFloat = 14
        static let button: CGFloat = 10
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var isDestructive = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Theme.Colors.background)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.button)
                    .fill(isDestructive ? Theme.Colors.error : Theme.Colors.brand)
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .opacity(configuration.isPressed ? 0.85 : 1.0)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    var isDestructive = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(isDestructive ? Theme.Colors.error : Theme.Colors.textPrimary)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.button)
                    .fill(Theme.Colors.surfaceElevated)
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.Radius.button)
                            .stroke(Theme.Colors.hairline, lineWidth: 1)
                    )
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}
