import Foundation

/// Risk-based position sizing for a long trade (decisions D1, D3, D4), plus fixed-amount sizing for trades without
/// a stop-loss (D18). Pure and deterministic.
///
/// Formulas follow CLAUDE.md → Domain Math. Amounts are rounded to paise *before* dividing: on raw doubles
/// `1000 / (110.20 − 110.00)` floors to 4999 shares instead of 5000.
nonisolated struct PositionSizer: Sendable, Equatable {
    let equity: Double
    let riskPercent: Double
    let entry: Double
    let stopLoss: Double
    let availableCash: Double
    let rrMultiplier: Double

    /// `equity × riskPercent / 100`, in paise.
    let riskAmount: Double
    /// `entry − stopLoss`, in paise; always greater than zero.
    let riskPerShare: Double
    /// Whole shares whose combined risk fits within `riskAmount`.
    let quantity: Int
    /// `quantity` capped by what `availableCash` buys at `entry`.
    let affordableQuantity: Int

    /// Returns `nil` for non-finite inputs; `equity`, `riskPercent`, `entry` or `rrMultiplier` ≤ 0;
    /// negative `availableCash`; or a stop-loss at or above entry.
    init?(
        equity: Double,
        riskPercent: Double,
        entry: Double,
        stopLoss: Double,
        availableCash: Double,
        rrMultiplier: Double = 2
    ) {
        guard [equity, riskPercent, entry, stopLoss, availableCash, rrMultiplier].allSatisfy(\.isFinite),
              equity > 0, riskPercent > 0, entry > 0, availableCash >= 0, rrMultiplier > 0
        else { return nil }

        let riskAmount = Money.roundToPaise(equity * riskPercent / 100)
        let riskPerShare = Money.roundToPaise(entry - stopLoss)
        guard riskPerShare > 0,
              let quantity = Self.wholeShares(riskAmount / riskPerShare),
              let affordableByCash = Self.wholeShares(availableCash / entry)
        else { return nil }

        self.equity = equity
        self.riskPercent = riskPercent
        self.entry = entry
        self.stopLoss = stopLoss
        self.availableCash = availableCash
        self.rrMultiplier = rrMultiplier
        self.riskAmount = riskAmount
        self.riskPerShare = riskPerShare
        self.quantity = quantity
        self.affordableQuantity = min(quantity, affordableByCash)
    }

    /// `true` when available cash cannot fund the risk-based `quantity`.
    var isCashConstrained: Bool { affordableQuantity < quantity }

    /// Capital needed for `quantity` shares, in paise.
    var capitalRequired: Double { capitalRequired(for: quantity) }

    /// Capital needed for `qty` shares at `entry`, in paise.
    func capitalRequired(for qty: Int) -> Double {
        Money.roundToPaise(Double(qty) * entry)
    }

    var target1to2: Double { target(forRR: 2) }
    var target1to3: Double { target(forRR: 3) }
    /// Target at the risk profile's reward multiple.
    var plannedTarget: Double { target(forRR: rrMultiplier) }

    /// `entry + rr × riskPerShare`, in paise.
    func target(forRR rr: Double) -> Double {
        Money.roundToPaise(entry + rr * riskPerShare)
    }

    /// Loss if the stop-loss is hit while holding `qty` shares, in paise.
    func maxLoss(for qty: Int) -> Double {
        Money.roundToPaise(Double(qty) * riskPerShare)
    }

    /// Reward-to-risk multiple (`2.0` for 1:2); `nil` unless `stopLoss < entry < target`.
    static func rewardToRisk(entry: Double, stopLoss: Double, target: Double) -> Double? {
        guard [entry, stopLoss, target].allSatisfy(\.isFinite), stopLoss < entry, entry < target else { return nil }
        return (target - entry) / (entry - stopLoss)
    }

    // MARK: Fixed-amount sizing (no stop-loss, D18)

    /// Whole shares that `amount` buys at `price`: `floor(paise(amount) / paise(price) + 1e-9)`.
    /// 0 for non-finite or non-positive inputs. ₹10,000 at ₹1,047 → 9.
    static func shares(forAmount amount: Double, price: Double) -> Int {
        guard amount.isFinite, price.isFinite, amount > 0, price > 0 else { return 0 }
        let price = Money.roundToPaise(price)
        guard price > 0 else { return 0 }
        return wholeShares(Money.roundToPaise(amount) / price) ?? 0
    }

    /// `shares(forAmount:price:)` capped by what `availableCash` buys at `price` (D4). 0 means not even one share
    /// can be bought.
    static func quantity(forAmount amount: Double, price: Double, availableCash: Double) -> Int {
        guard availableCash.isFinite, availableCash > 0 else { return 0 }
        return min(shares(forAmount: amount, price: price), shares(forAmount: availableCash, price: price))
    }

    /// Capital needed for `quantity` shares at `price`, in paise — the amount `TradeLedger.open` deducts.
    static func capitalRequired(quantity: Int, price: Double) -> Double {
        Money.roundToPaise(Double(quantity) * Money.roundToPaise(price))
    }

    /// `floor(value + 1e-9)` as a share count; `nil` for non-finite, negative or absurdly large values.
    private static func wholeShares(_ value: Double) -> Int? {
        let shares = (value + 1e-9).rounded(.down)
        guard shares.isFinite, shares >= 0, shares < 1e15 else { return nil }
        return Int(shares)
    }
}
