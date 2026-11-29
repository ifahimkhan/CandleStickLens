import SwiftData
import SwiftUI

/// One trade in the portfolio lists: what was bought, where it stands, and its P&L.
struct TradeRowView: View {
    let trade: PaperTrade

    private var figures: TradeFigures { TradeFigures(trade) }

    /// Unrealized P&L for open trades, realized P&L for closed ones.
    private var pnl: Double {
        (trade.isOpen ? PnLEngine.unrealizedPnL(figures) : PnLEngine.realizedPnL(figures)) ?? 0
    }

    private var pnlPercent: Double {
        (trade.isOpen ? PnLEngine.unrealizedPercent(figures) : PnLEngine.realizedPercent(figures)) ?? 0
    }

    private var markPrice: Double {
        trade.isOpen ? trade.currentPrice : (trade.exitPrice ?? trade.currentPrice)
    }

    private var statusTint: Color {
        switch trade.status {
        case .open: Theme.target
        case .closedWin: Theme.profit
        case .closedLoss: Theme.loss
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.m) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(trade.symbol)
                    .font(.headline)
                Text(trade.patternType)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("\(INRFormat.quantity(trade.quantity)) × \(INRFormat.currency(trade.entryPrice))")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: Theme.Spacing.s)
            VStack(alignment: .trailing, spacing: Theme.Spacing.xs) {
                Text("\(trade.isOpen ? "LTP" : "Exit") \(INRFormat.currency(markPrice))")
                    .font(.subheadline)
                    .monospacedDigit()
                Text("\(INRFormat.signedCurrency(pnl)) (\(INRFormat.signedPercent(pnlPercent)))")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.pnlColor(pnl))
                Pill(text: trade.status.displayName, tint: statusTint)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(spokenSummary)
    }

    /// e.g. "SUZLON, open, up ₹541.45".
    private var spokenSummary: String {
        let status = trade.status.displayName.lowercased()
        guard pnl != 0 else { return "\(trade.symbol), \(status), flat" }
        return "\(trade.symbol), \(status), \(pnl > 0 ? "up" : "down") \(INRFormat.currency(abs(pnl)))"
    }
}

#Preview {
    TradeRowView(trade: PreviewSampleData.sampleOpenTrade)
        .flatCard()
        .padding()
        .modelContainer(PreviewSampleData.shared)
}
