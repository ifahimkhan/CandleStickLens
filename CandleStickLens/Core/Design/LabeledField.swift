import SwiftUI

/// Outlined input with its label above it — "Qty.", "Price", "Stop-loss". The border turns accent while focused and
/// red while invalid. Pair with a text-backed `TextField` (`DecimalInput`), never `TextField(value:format:)`.
struct LabeledField<Content: View>: View {
    let label: String
    var prefix: String? = nil
    var isFocused = false
    var isInvalid = false
    @ViewBuilder let content: () -> Content

    private var borderColor: Color {
        if isInvalid { return Theme.loss }
        return isFocused ? Theme.accent : Theme.border
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(label)
                .font(.caption)
                .foregroundStyle(isInvalid ? Theme.loss : .secondary)
            HStack(spacing: Theme.Spacing.xs) {
                if let prefix {
                    Text(prefix)
                        .foregroundStyle(.secondary)
                }
                content()
            }
            .monospacedDigit()
            .padding(.horizontal, Theme.Spacing.m)
            .frame(minHeight: Theme.minTouch)
            .overlay(
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: isFocused || isInvalid ? 1.5 : Theme.borderWidth)
            )
        }
    }
}
