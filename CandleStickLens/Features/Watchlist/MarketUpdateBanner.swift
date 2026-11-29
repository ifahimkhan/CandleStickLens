import SwiftUI

/// Portfolio banner after a sync recorded new daily closes: up to which day, how many trades, and any stop-loss or
/// target a bar's low / high touched. Sync never closes a trade — the user decides in the trade sheet.
struct MarketUpdateBanner: View {
    let update: MarketUpdate
    var onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack(alignment: .center) {
                Label(title, systemImage: "arrow.triangle.2.circlepath")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.semibold))
                        .frame(minWidth: Theme.minTouch, minHeight: Theme.minTouch)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Dismiss")
            }
            ForEach(update.crossings) { crossing in
                Label(message(crossing),
                      systemImage: crossing.alert == .stopLossHit ? "exclamationmark.triangle.fill" : "flag.checkered")
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(crossing.alert == .stopLossHit ? Theme.loss : Theme.target)
            }
            if !update.crossings.isEmpty {
                Text("Open a trade to close it — syncing never closes trades.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, Theme.Spacing.m)
        .padding(.vertical, Theme.Spacing.xs)
        .flatCard(padding: 0)
    }

    private var title: String {
        let day = update.latestDay.map { " to \(MarketCalendar.text($0)) close" } ?? ""
        return "Prices updated\(day) · \(update.tradesUpdated) trade\(update.tradesUpdated == 1 ? "" : "s")"
    }

    private func message(_ crossing: MarketCrossing) -> String {
        let level = crossing.level.map(INRFormat.currency) ?? "—"
        let day = MarketCalendar.text(crossing.day)
        switch crossing.alert {
        case .stopLossHit:
            return "\(crossing.symbol): low \(INRFormat.currency(crossing.low)) touched stop-loss \(level) on \(day)."
        case .targetHit:
            return "\(crossing.symbol): high \(INRFormat.currency(crossing.high)) reached target \(level) on \(day)."
        }
    }
}

#Preview {
    MarketUpdateBanner(
        update: MarketUpdate(latestDay: 20_261_127, tradesUpdated: 3, closesRecorded: 6, crossings: [
            MarketCrossing(symbol: "SUZLON", alert: .stopLossHit, level: 51.15, day: 20_261_125,
                           close: 52.10, low: 51.00, high: 52.60),
            MarketCrossing(symbol: "BHARATBIJ", alert: .targetHit, level: 3_240, day: 20_261_127,
                           close: 3_230, low: 3_150, high: 3_255),
        ]),
        onDismiss: {}
    )
    .padding()
    .background(Theme.canvas)
}
