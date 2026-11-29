import SwiftUI

/// Summary-card surface: flat fill plus a 1 pt hairline border, radius 8. No shadow, gradient or material (D20).
struct CardModifier: ViewModifier {
    var padding: CGFloat

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .fill(Theme.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: Theme.borderWidth)
            )
    }
}

extension View {
    /// Wraps the view in a summary card.
    func flatCard(padding: CGFloat = Theme.Spacing.l) -> some View {
        modifier(CardModifier(padding: padding))
    }
}

/// A labelled figure — "Invested ₹14,658.00".
struct MetricTile: View {
    let title: String
    let value: String
    var subtitle: String? = nil
    var tone: Color? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.headline)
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
        .accessibilityElement(children: .combine)
    }
}

/// Small uppercase tag — BUY, SELL, COMPLETE, NSE, CNC.
struct Badge: View {
    let text: String
    var tint: Color = .secondary

    var body: some View {
        Text(text.uppercased())
            .font(.caption2.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 3, style: .continuous).fill(tint.opacity(0.12)))
    }
}

/// Selectable chip — pattern tags, OCR price candidates. Callers give the button a 44 pt hit area.
struct Pill: View {
    let text: String
    let tint: Color
    var isSelected = false

    var body: some View {
        Text(text)
            .font(.footnote)
            .monospacedDigit()
            .foregroundStyle(isSelected ? Color.white : tint)
            .padding(.horizontal, Theme.Spacing.m)
            .frame(minHeight: 32)
            .background(
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .fill(isSelected ? tint : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .strokeBorder(tint, lineWidth: Theme.borderWidth)
            )
    }
}

/// Every shared component on one screen — for previews and render checks.
struct ComponentGallery: View {
    @State private var tab = "Holdings"
    @State private var query = ""
    @State private var quantity = "9"
    @FocusState private var isSearching: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                TabStrip(items: ["Holdings", "Closed"], selection: $tab) { $0 }
                SearchField(prompt: "Search & add", text: $query, trailing: "2 / 50", focus: $isSearching)
                    .padding(.horizontal, Theme.Spacing.l)
                HStack(spacing: Theme.Spacing.m) {
                    Button("BUY") {}.buttonStyle(.filled(Theme.buy))
                    Button("SELL") {}.buttonStyle(.filled(Theme.sell))
                }
                .padding(.horizontal, Theme.Spacing.l)
                Button("View chart") {}.buttonStyle(.outline())
                    .padding(.horizontal, Theme.Spacing.l)
                LabeledField(label: "Qty.") {
                    TextField("0", text: $quantity)
                }
                .padding(.horizontal, Theme.Spacing.l)
                HStack(spacing: Theme.Spacing.s) {
                    Badge(text: "Buy", tint: Theme.buy)
                    Badge(text: "Sell", tint: Theme.sell)
                    Badge(text: "Complete", tint: Theme.profit)
                    Badge(text: "NSE")
                    Pill(text: "Bullish Hammer", tint: Theme.accent, isSelected: true)
                }
                .padding(.horizontal, Theme.Spacing.l)
                HStack {
                    MetricTile(title: "Invested", value: INRFormat.currency(14_658))
                    MetricTile(title: "P&L", value: INRFormat.signedCurrency(352.25), tone: Theme.profit)
                }
                .flatCard()
                .padding(.horizontal, Theme.Spacing.l)
                SwipeToConfirm(title: "Swipe to buy", tint: Theme.buy) {}
                    .padding(.horizontal, Theme.Spacing.l)
            }
            .padding(.vertical, Theme.Spacing.l)
        }
        .background(Theme.canvas)
    }
}

#Preview("Light") {
    ComponentGallery()
        .preferredColorScheme(.light)
}

#Preview("Dark") {
    ComponentGallery()
        .preferredColorScheme(.dark)
}
