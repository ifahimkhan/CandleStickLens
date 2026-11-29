import Foundation
import SwiftData
import Testing
@testable import CandleStickLens

/// `@MainActor` because `TradeLedger` and the SwiftData main context are main-actor types. Swift Testing creates
/// a fresh suite instance — and so a fresh in-memory store — for every test.
@MainActor
@Suite("TradeLedger")
struct TradeLedgerTests {
    let container: ModelContainer
    let ledger: TradeLedger

    init() throws {
        container = try ModelContainerFactory.make(inMemory: true)
        try DataSeeder.seedIfNeeded(in: container.mainContext)
        ledger = TradeLedger(context: container.mainContext)
    }

    private func tradeCount() throws -> Int {
        try container.mainContext.fetchCount(FetchDescriptor<PaperTrade>())
    }

    private func snapshotCount() throws -> Int {
        try container.mainContext.fetchCount(FetchDescriptor<PriceSnapshot>())
    }

    private func suzlon(
        symbol: String = " suzlon ",
        stopLoss: Double = 51.15,
        target: Double = 54.75,
        quantity: Int = 833
    ) -> TradeDraft {
        TradeDraft(symbol: symbol, patternType: "Bullish Hammer", entryPrice: 52.35,
                   stopLoss: stopLoss, targetPrice: target, quantity: quantity)
    }

    @Test("open deducts quantity × entry and stores the trade with its first snapshot")
    func open() throws {
        let trade = try ledger.open(suzlon())
        #expect(Money.isApproximatelyEqual(try ledger.wallet().availableCash, 56_392.45))
        #expect(try tradeCount() == 1)
        #expect(trade.symbol == "SUZLON", "symbols are trimmed and uppercased")
        #expect(trade.status == .open)
        #expect(trade.currentPrice == 52.35)
        #expect(trade.priceHistory.count == 1)
    }

    @Test("open refuses invalid drafts and leaves wallet and trades unchanged")
    func openRejections() throws {
        let rejections: [(case: String, draft: TradeDraft, error: LedgerError)] = [
            ("insufficient cash", suzlon(quantity: 5_000), .insufficientCash(required: 261_750, available: 100_000)),
            ("stop-loss at entry", suzlon(stopLoss: 52.35), .invalidLevels),
            ("target at entry", suzlon(target: 52.35), .invalidLevels),
            ("symbol with a space", suzlon(symbol: "SUZ LON"), .invalidSymbol),
            ("zero quantity", suzlon(quantity: 0), .invalidQuantity),
        ]
        for rejection in rejections {
            #expect(throws: rejection.error, "\(rejection.case)") { try ledger.open(rejection.draft) }
            #expect(try ledger.wallet().availableCash == 100_000, "\(rejection.case): cash unchanged")
            #expect(try tradeCount() == 0, "\(rejection.case): no trade stored")
        }
    }

    @Test("recordPrice appends a snapshot each time and flags stop-loss and target crossings")
    func recordPrice() throws {
        let trade = try ledger.open(suzlon())
        #expect(try ledger.recordPrice(51.00, for: trade) == .stopLossHit)
        #expect(trade.priceHistory.count == 2)
        #expect(try ledger.recordPrice(55.00, for: trade) == .targetHit)
        #expect(trade.priceHistory.count == 3)
        #expect(try ledger.recordPrice(53.00, for: trade) == nil)
        #expect(trade.priceHistory.count == 4)
        #expect(trade.currentPrice == 53.00)

        try ledger.close(trade, at: 53.00)
        #expect(throws: LedgerError.tradeNotOpen) { try ledger.recordPrice(54, for: trade) }
    }

    @Test("Closing at target credits quantity × exit and records a win")
    func closeAtTarget() throws {
        let trade = try ledger.open(suzlon())
        let exitDate = Date(timeIntervalSince1970: 1_800_000_000)
        try ledger.close(trade, at: 54.75, on: exitDate)
        #expect(Money.isApproximatelyEqual(try ledger.wallet().availableCash, 101_999.20))
        #expect(trade.status == .closedWin)
        #expect(trade.exitPrice == 54.75)
        #expect(trade.exitDate == exitDate)
        #expect(trade.currentPrice == 54.75)
        #expect(trade.priceHistory.count == 2)
        #expect(throws: LedgerError.tradeNotOpen) { try ledger.close(trade, at: 55) }
    }

    @Test("Closing at entry restores cash exactly and counts as a loss")
    func closeAtEntry() throws {
        let trade = try ledger.open(suzlon())
        try ledger.close(trade, at: 52.35)
        #expect(try ledger.wallet().availableCash == 100_000)
        #expect(trade.status == .closedLoss)
    }

    @Test("topUp raises initial capital and cash; non-positive amounts are refused")
    func topUp() throws {
        try ledger.topUp(50_000)
        let wallet = try ledger.wallet()
        #expect(Money.isApproximatelyEqual(wallet.initialCapital, 150_000))
        #expect(Money.isApproximatelyEqual(wallet.availableCash, 150_000))
        #expect(throws: LedgerError.invalidAmount) { try ledger.topUp(0) }
        #expect(throws: LedgerError.invalidAmount) { try ledger.topUp(-10) }
        #expect(Money.isApproximatelyEqual(try ledger.wallet().availableCash, 150_000))
    }

    @Test("reset deletes every trade and snapshot and restarts the wallet")
    func reset() throws {
        let trade = try ledger.open(suzlon())
        try ledger.recordPrice(53, for: trade)
        #expect(try snapshotCount() == 2)

        try ledger.reset(capital: 200_000)
        #expect(try tradeCount() == 0)
        #expect(try snapshotCount() == 0, "snapshots cascade with their trade")
        let wallet = try ledger.wallet()
        #expect(wallet.initialCapital == 200_000)
        #expect(wallet.availableCash == 200_000)
        #expect(throws: LedgerError.invalidAmount) { try ledger.reset(capital: 0) }
    }

    @Test("riskProfile returns the seeded profile")
    func riskProfile() throws {
        let profile = try ledger.riskProfile()
        #expect(profile.riskPercentPerTrade == 1.0)
        #expect(profile.defaultRRMultiplier == 2.0)
    }
}
