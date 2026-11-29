import Foundation
import Testing
@testable import CandleStickLens

/// Plain (nonisolated) suite over `TradeFigures` values — no SwiftData involved.
@Suite("PnLEngine")
struct PnLEngineTests {
    private func openTrade(_ pattern: String = "Bullish Hammer", entry: Double, ltp: Double, quantity: Int) -> TradeFigures {
        TradeFigures(patternType: pattern, status: .open, entryPrice: entry, currentPrice: ltp, quantity: quantity)
    }

    private func closedTrade(_ pattern: String, entry: Double, exit: Double, quantity: Int) -> TradeFigures {
        TradeFigures(
            patternType: pattern,
            status: PnLEngine.closingStatus(entryPrice: entry, exitPrice: exit),
            entryPrice: entry,
            currentPrice: exit,
            quantity: quantity,
            exitPrice: exit
        )
    }

    @Test("Opening debits and closing credits cash, in paise")
    func cashDebitAndCredit() {
        let afterOpening = PnLEngine.cashAfterOpening(cash: 100_000, quantity: 833, entryPrice: 52.35)
        #expect(Money.isApproximatelyEqual(afterOpening, 56_392.45))
        let afterClosing = PnLEngine.cashAfterClosing(cash: afterOpening, quantity: 833, exitPrice: 54.75)
        #expect(Money.isApproximatelyEqual(afterClosing, 101_999.20))
        #expect(PnLEngine.cashAfterClosing(cash: afterOpening, quantity: 833, exitPrice: 52.35) == 100_000,
                "closing at entry restores cash exactly")
    }

    @Test("Realized and unrealized P&L in ₹ and %, and the one-trade summary")
    func realizedAndUnrealized() {
        let won = closedTrade("Bullish Hammer", entry: 52.35, exit: 54.75, quantity: 833)
        #expect(Money.isApproximatelyEqual(PnLEngine.realizedPnL(won) ?? .nan, 1_999.20))
        #expect(abs((PnLEngine.realizedPercent(won) ?? .nan) - 4.5845) < 0.0001)
        #expect(PnLEngine.unrealizedPnL(won) == nil)

        let position = openTrade(entry: 52.35, ltp: 53, quantity: 833)
        #expect(Money.isApproximatelyEqual(PnLEngine.unrealizedPnL(position) ?? .nan, 541.45))
        #expect(abs((PnLEngine.unrealizedPercent(position) ?? .nan) - 1.2416) < 0.0001)
        #expect(PnLEngine.realizedPnL(position) == nil)

        let summary = PnLEngine.summary(availableCash: 56_392.45, initialCapital: 100_000, trades: [position])
        #expect(Money.isApproximatelyEqual(summary.equity, 100_541.45))
        #expect(Money.isApproximatelyEqual(summary.unrealizedPnL, 541.45))
        #expect(summary.openCount == 1 && summary.closedCount == 0)
    }

    @Test("realized + unrealized == equity − initial capital on a mixed portfolio")
    func invariantOnMixedPortfolio() {
        // Two trades opened and closed, then two still open — cash replayed through the engine.
        var cash = 100_000.0
        cash = PnLEngine.cashAfterOpening(cash: cash, quantity: 833, entryPrice: 52.35)
        cash = PnLEngine.cashAfterClosing(cash: cash, quantity: 833, exitPrice: 54.75)
        cash = PnLEngine.cashAfterOpening(cash: cash, quantity: 400, entryPrice: 140)
        cash = PnLEngine.cashAfterClosing(cash: cash, quantity: 400, exitPrice: 137.50)
        cash = PnLEngine.cashAfterOpening(cash: cash, quantity: 16, entryPrice: 3_120)
        cash = PnLEngine.cashAfterOpening(cash: cash, quantity: 500, entryPrice: 85)
        let trades = [
            closedTrade("Bullish Hammer", entry: 52.35, exit: 54.75, quantity: 833),
            closedTrade("Morning Star", entry: 140, exit: 137.50, quantity: 400),
            openTrade("Channel Breakout", entry: 3_120, ltp: 3_150, quantity: 16),
            openTrade("Bullish Engulfing", entry: 85, ltp: 84.10, quantity: 500),
        ]

        let summary = PnLEngine.summary(availableCash: cash, initialCapital: 100_000, trades: trades)
        #expect(Money.isApproximatelyEqual(summary.realizedPnL, 999.20))
        #expect(Money.isApproximatelyEqual(summary.unrealizedPnL, 30))
        #expect(Money.isApproximatelyEqual(summary.equity, 101_029.20))
        #expect(Money.isApproximatelyEqual(summary.realizedPnL + summary.unrealizedPnL, summary.equity - 100_000))
        #expect(Money.isApproximatelyEqual(summary.totalPnL, summary.equity - 100_000))
        #expect(summary.openCount == 2 && summary.closedCount == 2)
        #expect(Money.isApproximatelyEqual(summary.openCost, 92_420), "16 × 3,120 + 500 × 85")
        #expect(Money.isApproximatelyEqual(summary.marketValue, 92_450), "16 × 3,150 + 500 × 84.10")
        #expect(Money.isApproximatelyEqual(summary.marketValue - summary.openCost, summary.unrealizedPnL))
    }

    @Test("Only an exit above entry is a win; breakeven counts as a loss (D5)")
    func closingStatus() {
        #expect(PnLEngine.closingStatus(entryPrice: 52.35, exitPrice: 54.75) == .closedWin)
        #expect(PnLEngine.closingStatus(entryPrice: 52.35, exitPrice: 52.35) == .closedLoss)
        #expect(PnLEngine.closingStatus(entryPrice: 52.35, exitPrice: 51.15) == .closedLoss)
    }

    @Test("Win rate per pattern counts closed trades only, most-traded pattern first")
    func winRates() throws {
        let trades = [
            closedTrade("Bullish Hammer", entry: 100, exit: 110, quantity: 1),
            closedTrade("Bullish Hammer", entry: 100, exit: 105, quantity: 1),
            closedTrade("Bullish Hammer", entry: 100, exit: 95, quantity: 1),
            closedTrade("Morning Star", entry: 100, exit: 120, quantity: 1),
            openTrade("Bullish Hammer", entry: 100, ltp: 90, quantity: 1),
            openTrade("Channel Breakout", entry: 100, ltp: 101, quantity: 1),
        ]
        let rates = PnLEngine.winRates(trades)
        #expect(rates.map(\.patternType) == ["Bullish Hammer", "Morning Star"])
        let hammer = try #require(rates.first)
        #expect(hammer.wins == 2 && hammer.closed == 3)
        #expect(abs(hammer.rate - 2.0 / 3.0) < 1e-9)
        #expect(!rates.contains { $0.patternType == "Channel Breakout" }, "open-only patterns are omitted")
    }
}
