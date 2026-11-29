import SwiftUI

/// Solid action button — BUY (blue), SELL / Exit (orange) and other primary actions. Greys out when disabled.
struct FilledButtonStyle: ButtonStyle {
    var tint: Color

    func makeBody(configuration: Configuration) -> some View {
        FilledLabel(configuration: configuration, tint: tint)
    }

    private struct FilledLabel: View {
        let configuration: ButtonStyleConfiguration
        let tint: Color
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: Theme.minTouch)
                .background(
                    RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                        .fill(isEnabled ? tint : Color.secondary.opacity(0.35))
                )
                .opacity(configuration.isPressed ? 0.85 : 1)
                .contentShape(Rectangle())
        }
    }
}

/// Outlined secondary button — "View chart", "Add", "Import CSV".
struct OutlineButtonStyle: ButtonStyle {
    var tint: Color
    var fullWidth: Bool

    func makeBody(configuration: Configuration) -> some View {
        OutlineLabel(configuration: configuration, tint: tint, fullWidth: fullWidth)
    }

    private struct OutlineLabel: View {
        let configuration: ButtonStyleConfiguration
        let tint: Color
        let fullWidth: Bool
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isEnabled ? tint : Color.secondary)
                .padding(.horizontal, Theme.Spacing.l)
                .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: Theme.minTouch)
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                        .strokeBorder(isEnabled ? tint : Theme.border, lineWidth: Theme.borderWidth)
                )
                .opacity(configuration.isPressed ? 0.6 : 1)
                .contentShape(Rectangle())
        }
    }
}

extension ButtonStyle where Self == FilledButtonStyle {
    /// `.buttonStyle(.filled(Theme.buy))`
    static func filled(_ tint: Color) -> FilledButtonStyle {
        FilledButtonStyle(tint: tint)
    }
}

extension ButtonStyle where Self == OutlineButtonStyle {
    /// `.buttonStyle(.outline())`
    static func outline(_ tint: Color = Theme.accent, fullWidth: Bool = true) -> OutlineButtonStyle {
        OutlineButtonStyle(tint: tint, fullWidth: fullWidth)
    }
}
