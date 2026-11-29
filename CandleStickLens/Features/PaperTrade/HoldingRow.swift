import SwiftData
import SwiftUI

/// One trade in the Portfolio list, broker style (D20):
///
///     Qty. 9 · Avg. 1,047.00          +2.41%
///     NAM-INDIA                      +227.25
///     Channel Ascending       LTP 1,072.25
///
/// Open trades show unrealized P&L at the LTP; closed trades show realized P&L at the exit, with a WIN / LOSS badge.
struct HoldingRow: View {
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

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("Qty. \(INRFormat.quantity(trade.quantity)) · Avg. \(INRFormat.currency(trade.entryPrice))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(INRFormat.signedPercent(pnlPercent))
                    .font(.caption)
                    .foregroundStyle(Theme.pnlColor(pnl))
            }
            HStack(alignment: .firstTextBaseline) {
                Text(trade.symbol)
                    .font(.subheadline.weight(.medium))
                if !trade.isOpen {
                    Badge(text: trade.status.displayName, tint: trade.status == .closedWin ? Theme.profit : Theme.loss)
                }
                Spacer()
                Text(INRFormat.signedCurrency(pnl))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.pnlColor(pnl))
            }
            HStack {
                Text(trade.patternType)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                Text("\(trade.isOpen ? "LTP" : "Exit") \(INRFormat.currency(markPrice))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .monospacedDigit()
        .padding(.vertical, Theme.Spacing.m)
        .contentShape(Rectangle())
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
    HoldingRow(trade: PreviewSampleData.sampleOpenTrade)
        .padding()
        .modelContainer(PreviewSampleData.shared)
}
