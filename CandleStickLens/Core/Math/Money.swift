import Foundation

/// Rounding helpers for ₹ amounts. Every stored wallet mutation is rounded to paise.
nonisolated enum Money {
    /// Rounds to 2 decimals (paise), half away from zero.
    static func roundToPaise(_ value: Double) -> Double {
        (value * 100).rounded() / 100
    }

    /// Snaps a price to the nearest tick — ₹0.05 by default (decision D12) — then rounds to paise.
    static func snap(_ value: Double, tick: Double = 0.05) -> Double {
        roundToPaise((value / tick).rounded() * tick)
    }

    /// Compares two amounts within a paise-level tolerance.
    static func isApproximatelyEqual(_ a: Double, _ b: Double, tolerance: Double = 0.005) -> Bool {
        abs(a - b) <= tolerance
    }
}
