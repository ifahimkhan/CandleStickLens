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
        stopLoss: Double? = 51.15,
        target: Double? = 54.75,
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
            ("stop-loss above entry, no target", suzlon(stopLoss: 53, target: nil), .invalidLevels),
            ("target below entry, no stop-loss", suzlon(stopLoss: nil, target: 52), .invalidLevels),
            ("zero stop-loss", suzlon(stopLoss: 0), .invalidLevels),
            ("symbol with a space", suzlon(symbol: "SUZ LON"), .invalidSymbol),
            ("zero quantity", suzlon(quantity: 0), .invalidQuantity),
        ]
        for rejection in rejections {
            #expect(throws: rejection.error, "\(rejection.case)") { try ledger.open(rejection.draft) }
            #expect(try ledger.wallet().availableCash == 100_000, "\(rejection.case): cash unchanged")
            #expect(try tradeCount() == 0, "\(rejection.case): no trade stored")
        }
    }

    @Test("A trade without stop-loss or target opens, deducts cash and never raises level alerts (D17)")
    func openWithoutLevels() throws {
        let trade = try ledger.open(TradeDraft(
            symbol: "NAM-INDIA", patternType: "Channel Ascending", entryPrice: 1_047, quantity: 9
        ))
        #expect(trade.stopLoss == nil && trade.targetPrice == nil)
        #expect(Money.isApproximatelyEqual(try ledger.wallet().availableCash, 90_577))
        #expect(try ledger.recordPrice(1, for: trade) == nil)
        #expect(try ledger.recordPrice(9_999, for: trade) == nil)
        #expect(trade.priceHistory.count == 3)
    }

    @Test("Only the level that is set is checked")
    func openWithOneLevel() throws {
        let stopOnly = try ledger.open(suzlon(target: nil, quantity: 10))
        #expect(try ledger.recordPrice(99, for: stopOnly) == nil, "no target to reach")
        #expect(try ledger.recordPrice(51, for: stopOnly) == .stopLossHit)
        let targetOnly = try ledger.open(suzlon(stopLoss: nil, quantity: 10))
        #expect(try ledger.recordPrice(1, for: targetOnly) == nil, "no stop-loss to hit")
        #expect(try ledger.recordPrice(55, for: targetOnly) == .targetHit)
    }

    @Test("recordPrices stores bars oldest first in one go and reports the first crossing by low / high")
    func recordPrices() throws {
        let trade = try ledger.open(suzlon())
        let day = { (n: Double) in Date(timeIntervalSince1970: 1_800_000_000 + n * 86_400) }
        let crossing = try ledger.recordPrices([
            PriceObservation(price: 54.90, low: 54.00, high: 55.00, timestamp: day(3)),
            PriceObservation(price: 52.60, low: 51.10, high: 52.80, timestamp: day(1)),
            PriceObservation(price: 52.90, low: 52.50, high: 53.20, timestamp: day(2)),
        ], for: trade)
        #expect(crossing?.alert == .stopLossHit, "day 1's low 51.10 touched SL 51.15 although it closed above")
        #expect(crossing?.observation.timestamp == day(1))
        #expect(trade.currentPrice == 54.90, "newest close becomes the current price")
        #expect(trade.sortedHistory.map(\.price) == [52.35, 52.60, 52.90, 54.90])
        #expect(try ledger.recordPrices([], for: trade) == nil)

        #expect(throws: LedgerError.invalidPrice) {
            try ledger.recordPrices([
                PriceObservation(price: 53, timestamp: day(4)), PriceObservation(price: 0, timestamp: day(5)),
            ], for: trade)
        }
        #expect(trade.priceHistory.count == 4, "an invalid bar records none of the batch")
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

@Suite("PriceAlert")
struct PriceAlertTests {
    @Test("A price range is checked against the levels that are set; a bar spanning both reports the stop-loss",
          arguments: [
              (51.00, 53.00, 51.15, 54.75, PriceAlert?.some(.stopLossHit)),
              (52.00, 55.00, 51.15, 54.75, PriceAlert?.some(.targetHit)),
              (51.00, 55.00, 51.15, 54.75, PriceAlert?.some(.stopLossHit)),
              (52.00, 54.00, 51.15, 54.75, PriceAlert?.none),
              (51.15, 51.15, 51.15, 54.75, PriceAlert?.some(.stopLossHit)),
              (54.75, 54.75, 51.15, 54.75, PriceAlert?.some(.targetHit)),
          ] as [(Double, Double, Double, Double, PriceAlert?)])
    func evaluate(low: Double, high: Double, stopLoss: Double, target: Double, expected: PriceAlert?) {
        #expect(PriceAlert.evaluate(low: low, high: high, stopLoss: stopLoss, target: target) == expected)
    }

    @Test("Without levels nothing is ever flagged")
    func noLevels() {
        #expect(PriceAlert.evaluate(low: 1, high: 10_000, stopLoss: nil, target: nil) == nil)
        #expect(PriceAlert.evaluate(low: 1, high: 10_000, stopLoss: nil, target: 54.75) == .targetHit)
        #expect(PriceAlert.evaluate(low: 1, high: 10_000, stopLoss: 51.15, target: nil) == .stopLossHit)
    }
}
