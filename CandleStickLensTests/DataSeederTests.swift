import Foundation
import SwiftData
import Testing
@testable import CandleStickLens

@MainActor
@Suite("DataSeeder")
struct DataSeederTests {
    @Test("Seeding twice leaves exactly one wallet and one risk profile")
    func seedingIsIdempotent() throws {
        let container = try ModelContainerFactory.make(inMemory: true)
        let context = container.mainContext
        try DataSeeder.seedIfNeeded(in: context)
        try DataSeeder.seedIfNeeded(in: context)

        let wallets = try context.fetch(FetchDescriptor<VirtualWallet>())
        let profiles = try context.fetch(FetchDescriptor<UserRiskProfile>())
        #expect(wallets.count == 1)
        #expect(profiles.count == 1)
        #expect(wallets.first?.initialCapital == 100_000)
        #expect(wallets.first?.availableCash == 100_000)
        #expect(profiles.first?.riskPercentPerTrade == 1.0)
        #expect(profiles.first?.defaultRRMultiplier == 2.0)
        #expect(profiles.first?.amountPerTrade == nil, "not seeded: nil reads as the default (D18)")
        #expect(profiles.first?.resolvedAmountPerTrade == 10_000)
        withExtendedLifetime(container) {}
    }

    @Test("Wallet and profile are seeded independently, never overwriting existing data")
    func seedingIsIndependent() throws {
        let container = try ModelContainerFactory.make(inMemory: true)
        let context = container.mainContext
        context.insert(VirtualWallet(initialCapital: 5_000, availableCash: 4_000))
        try context.save()

        try DataSeeder.seedIfNeeded(in: context)
        let wallets = try context.fetch(FetchDescriptor<VirtualWallet>())
        #expect(wallets.count == 1)
        #expect(wallets.first?.availableCash == 4_000)
        #expect(try context.fetchCount(FetchDescriptor<UserRiskProfile>()) == 1)
        withExtendedLifetime(container) {}
    }
}
