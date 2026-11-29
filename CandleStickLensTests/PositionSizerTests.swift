import Foundation
import Testing
@testable import CandleStickLens

/// Plain (nonisolated) suite — compiling at all also proves `PositionSizer` and `Money` are `nonisolated`.
@Suite("PositionSizer and Money")
struct PositionSizerTests {
    @Test("Standard long: ₹1,00,000 equity, 1% risk, entry 52.35, SL 51.15")
    func standardLong() throws {
        let sizer = try #require(PositionSizer(
            equity: 100_000, riskPercent: 1, entry: 52.35, stopLoss: 51.15, availableCash: 100_000
        ))
        #expect(Money.isApproximatelyEqual(sizer.riskAmount, 1_000))
        #expect(Money.isApproximatelyEqual(sizer.riskPerShare, 1.20))
        #expect(sizer.quantity == 833)
        #expect(sizer.affordableQuantity == 833)
        #expect(Money.isApproximatelyEqual(sizer.capitalRequired, 43_607.55))
        #expect(Money.isApproximatelyEqual(sizer.target1to2, 54.75))
        #expect(Money.isApproximatelyEqual(sizer.target1to3, 55.95))
        #expect(!sizer.isCashConstrained)
    }

    @Test("Paise rounding before dividing gives 5000 shares, where raw doubles give 4999")
    func floatTrap() throws {
        let sizer = try #require(PositionSizer(
            equity: 100_000, riskPercent: 1, entry: 110.20, stopLoss: 110.00, availableCash: 1_000_000
        ))
        #expect(sizer.quantity == 5_000)
        #expect(Int((1_000 / (110.20 - 110.00)).rounded(.down)) == 4_999, "documents the trap the sizer avoids")
    }

    @Test("Available cash caps the quantity")
    func cashConstrained() throws {
        let sizer = try #require(PositionSizer(
            equity: 100_000, riskPercent: 1, entry: 52.35, stopLoss: 51.15, availableCash: 20_000
        ))
        #expect(sizer.quantity == 833)
        #expect(sizer.affordableQuantity == 382)
        #expect(sizer.isCashConstrained)
    }

    @Test("Targets, max loss and reward : risk")
    func targetsAndRisk() throws {
        let sizer = try #require(PositionSizer(
            equity: 100_000, riskPercent: 1, entry: 52.35, stopLoss: 51.15, availableCash: 100_000, rrMultiplier: 2.5
        ))
        #expect(Money.isApproximatelyEqual(sizer.plannedTarget, 55.35))
        #expect(Money.isApproximatelyEqual(sizer.target(forRR: 1), 53.55))
        #expect(Money.isApproximatelyEqual(sizer.maxLoss(for: 833), 999.60))
        #expect(Money.isApproximatelyEqual(sizer.capitalRequired(for: 100), 5_235))
        let ratio = try #require(PositionSizer.rewardToRisk(entry: 52.35, stopLoss: 51.15, target: 54.75))
        #expect(abs(ratio - 2) < 1e-9)
        #expect(PositionSizer.rewardToRisk(entry: 52.35, stopLoss: 53, target: 54.75) == nil)
        #expect(PositionSizer.rewardToRisk(entry: 52.35, stopLoss: 51.15, target: 52) == nil)
    }

    @Test("Invalid inputs return nil", arguments: [
        (50.0, 50.0, 1.0, 100_000.0),  // stop-loss equal to entry
        (50.0, 51.0, 1.0, 100_000.0),  // stop-loss above entry
        (50.0, 49.0, 0.0, 100_000.0),  // zero risk percent
        (0.0, -1.0, 1.0, 100_000.0),   // zero entry
        (.nan, 49.0, 1.0, 100_000.0),  // non-finite entry
        (50.0, 49.0, 1.0, -1.0),       // negative equity
    ])
    func invalidInputs(entry: Double, stopLoss: Double, riskPercent: Double, equity: Double) {
        #expect(PositionSizer(
            equity: equity, riskPercent: riskPercent, entry: entry, stopLoss: stopLoss, availableCash: 10_000
        ) == nil)
    }

    @Test("Fixed-amount sizing without a stop-loss (D18): ₹10,000 at ₹1,047 buys 9 shares for ₹9,423")
    func amountSizing() {
        #expect(PositionSizer.shares(forAmount: 10_000, price: 1_047) == 9)
        #expect(PositionSizer.quantity(forAmount: 10_000, price: 1_047, availableCash: 100_000) == 9)
        #expect(Money.isApproximatelyEqual(PositionSizer.capitalRequired(quantity: 9, price: 1_047), 9_423))
        #expect(PositionSizer.shares(forAmount: 1_000, price: 110.20 - 110.00) == 5_000, "paise rounding first")
    }

    @Test("Fixed-amount sizing is capped by cash and is 0 when nothing can be bought")
    func amountSizingLimits() {
        #expect(PositionSizer.quantity(forAmount: 10_000, price: 1_047, availableCash: 5_000) == 4)
        #expect(PositionSizer.quantity(forAmount: 10_000, price: 1_047, availableCash: 9_423) == 9, "exact cash")
        #expect(PositionSizer.quantity(forAmount: 1_000, price: 1_047, availableCash: 100_000) == 0)
        #expect(PositionSizer.quantity(forAmount: 10_000, price: 1_047, availableCash: 0) == 0)
        #expect(PositionSizer.shares(forAmount: 0, price: 1_047) == 0)
        #expect(PositionSizer.shares(forAmount: 10_000, price: -5) == 0)
        #expect(PositionSizer.shares(forAmount: .nan, price: 1_047) == 0)
        #expect(PositionSizer.shares(forAmount: 10_000, price: .infinity) == 0)
    }

    @Test("Money.snap rounds to the ₹0.05 tick", arguments: [
        (52.37, 52.35), (52.38, 52.40), (3_121.12, 3_121.10), (3_121.13, 3_121.15),
    ])
    func snapToTick(value: Double, expected: Double) {
        #expect(Money.isApproximatelyEqual(Money.snap(value), expected))
    }
}
