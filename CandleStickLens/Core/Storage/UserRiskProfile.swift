import Foundation
import SwiftData

/// The single risk configuration used for position sizing, created once by `DataSeeder`.
@Model
final class UserRiskProfile {
    /// Percent units: `1.0` means 1% of equity is risked per trade.
    var riskPercentPerTrade: Double
    /// Reward multiple of risk for the planned target: `2.0` means 1:2.
    var defaultRRMultiplier: Double

    init(riskPercentPerTrade: Double, defaultRRMultiplier: Double) {
        self.riskPercentPerTrade = riskPercentPerTrade
        self.defaultRRMultiplier = defaultRRMultiplier
    }
}
