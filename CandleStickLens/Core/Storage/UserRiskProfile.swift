import Foundation
import SwiftData

/// The single risk configuration used for position sizing, created once by `DataSeeder`.
@Model
final class UserRiskProfile {
    /// Percent units: `1.0` means 1% of equity is risked per trade.
    var riskPercentPerTrade: Double
    /// Reward multiple of risk for the planned target: `2.0` means 1:2.
    var defaultRRMultiplier: Double
    /// ₹ invested per stock when a trade has no stop-loss (D18); `nil` means `DataSeeder.defaultAmountPerTrade`.
    /// Optional so stores created before this field existed migrate without needing a default value.
    var amountPerTrade: Double?

    init(riskPercentPerTrade: Double, defaultRRMultiplier: Double, amountPerTrade: Double? = nil) {
        self.riskPercentPerTrade = riskPercentPerTrade
        self.defaultRRMultiplier = defaultRRMultiplier
        self.amountPerTrade = amountPerTrade
    }

    /// The amount per stock actually used for sizing: `amountPerTrade`, or ₹10,000 when unset.
    var resolvedAmountPerTrade: Double { amountPerTrade ?? DataSeeder.defaultAmountPerTrade }
}
