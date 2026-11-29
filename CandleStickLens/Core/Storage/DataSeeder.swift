import Foundation
import SwiftData

/// First-launch seeding of the singleton wallet and risk profile. Safe to call on every launch.
enum DataSeeder {
    /// ₹1,00,000 starting capital.
    static let defaultCapital: Double = 100_000
    /// 1% of equity at risk per trade.
    static let defaultRiskPercent: Double = 1.0
    /// 1:2 reward-to-risk target.
    static let defaultRRMultiplier: Double = 2.0
    /// ₹10,000 per stock for trades without a stop-loss (D18). Not seeded: `UserRiskProfile.amountPerTrade` stays
    /// `nil` until the user changes it, and `nil` reads as this value.
    nonisolated static let defaultAmountPerTrade: Double = 10_000

    /// Inserts a `VirtualWallet` and a `UserRiskProfile` only when none exists — each checked independently —
    /// and saves only if something was inserted.
    static func seedIfNeeded(in context: ModelContext) throws {
        var didInsert = false

        if try context.fetchCount(FetchDescriptor<VirtualWallet>()) == 0 {
            context.insert(VirtualWallet(initialCapital: defaultCapital, availableCash: defaultCapital))
            didInsert = true
        }
        if try context.fetchCount(FetchDescriptor<UserRiskProfile>()) == 0 {
            context.insert(UserRiskProfile(
                riskPercentPerTrade: defaultRiskPercent,
                defaultRRMultiplier: defaultRRMultiplier
            ))
            didInsert = true
        }

        if didInsert {
            try context.save()
        }
    }
}
