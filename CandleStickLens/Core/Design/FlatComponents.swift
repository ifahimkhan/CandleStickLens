import SwiftUI

/// Flat 2.0 surface: solid fill plus a 1 pt hairline border. No shadow, gradient or material.
struct FlatCardModifier: ViewModifier {
    var padding: CGFloat

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .fill(Theme.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: Theme.borderWidth)
            )
    }
}

extension View {
    /// Wraps the view in a flat card surface.
    func flatCard(padding: CGFloat = Theme.Spacing.l) -> some View {
        modifier(FlatCardModifier(padding: padding))
    }
}

/// A labelled metric — ₹ amount, count or percentage — on a flat card.
struct MetricTile: View {
    let title: String
    let value: String
    var subtitle: String? = nil
    var tone: Color? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(tone ?? .primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let subtitle {
                Text(subtitle)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .flatCard()
        .accessibilityElement(children: .combine)
    }
}

/// Compact capsule label — a status, pattern or win-rate chip.
struct Pill: View {
    let text: String
    let tint: Color

    var body: some View {
        Text(text)
            .font(.footnote)
            .monospacedDigit()
            .foregroundStyle(tint)
            .padding(.horizontal, Theme.Spacing.m)
            .frame(minHeight: 28)
            .background(Capsule().fill(tint.opacity(0.12)))
            .overlay(Capsule().strokeBorder(tint, lineWidth: Theme.borderWidth))
    }
}

private struct FlatComponentsGallery: View {
    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.m) {
                HStack(spacing: Theme.Spacing.m) {
                    MetricTile(title: "Virtual Equity", value: INRFormat.currency(100_541.45))
                    MetricTile(
                        title: "Unrealized P&L",
                        value: INRFormat.signedCurrency(541.45),
                        subtitle: INRFormat.signedPercent(1.24),
                        tone: Theme.pnlColor(541.45)
                    )
                }
                HStack(spacing: Theme.Spacing.s) {
                    Pill(text: "Open", tint: Theme.target)
                    Pill(text: "Win", tint: Theme.profit)
                    Pill(text: "Loss", tint: Theme.loss)
                }
                Text("Flat card content")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .flatCard()
            }
            .padding(Theme.Spacing.l)
        }
        .background(Theme.canvas)
    }
}

#Preview("Light") {
    FlatComponentsGallery()
        .preferredColorScheme(.light)
}

#Preview("Dark") {
    FlatComponentsGallery()
        .preferredColorScheme(.dark)
}
