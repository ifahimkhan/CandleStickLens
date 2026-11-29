import Foundation
import SwiftData
import Testing
@testable import CandleStickLens

/// A wall-clock time in IST.
private func ist(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    MarketCalendar.calendar.date(from: DateComponents(
        year: day / 10_000, month: day / 100 % 100, day: day % 100, hour: hour, minute: minute
    ))!
}

@Suite("BarReplay")
struct BarReplayTests {
    private let bars: [String: [DailyBar]] = [
        "NAM-INDIA": [
            DailyBar(date: 20_261_125, open: 1_040.65, high: 1_045.85, low: 1_017.70, close: 1_030, volume: 1),
            DailyBar(date: 20_261_126, open: 1_031.90, high: 1_060.30, low: 1_025.00, close: 1_050, volume: 1),
            DailyBar(date: 20_261_127, open: 1_051.75, high: 1_061.00, low: 1_036.00, close: 1_047, volume: 1),
        ],
    ]

    @Test("Bars that closed after the trade's last price are planned oldest first, stamped 15:30 IST")
    func newBarsOnly() {
        let id = UUID()
        let plan = BarReplay.plan(
            trades: [ReplayTrade(id: id, symbol: "NAM-INDIA", after: ist(20_261_125, 16))],
            bars: bars, now: ist(20_261_129, 12)
        )
        #expect(plan.observations[id]?.map(\.price) == [1_050, 1_047])
        #expect(plan.observations[id]?.map(\.timestamp) == [ist(20_261_126, 15, 30), ist(20_261_127, 15, 30)])
        #expect(plan.observations[id]?.first?.low == 1_025)
        #expect(plan.observations[id]?.first?.high == 1_060.30)
        #expect(plan.latestDay == 20_261_127)
        #expect(plan.missingSymbols.isEmpty)
    }

    @Test("A trade opened during a session gets that day's close; a snapshot at the close itself is not repeated")
    func entryDay() {
        let during = UUID()
        let atClose = UUID()
        let plan = BarReplay.plan(trades: [
            ReplayTrade(id: during, symbol: "NAM-INDIA", after: ist(20_261_127, 10)),
            ReplayTrade(id: atClose, symbol: "NAM-INDIA.NS", after: ist(20_261_127, 15, 30)),
        ], bars: bars, now: ist(20_261_129, 12))
        #expect(plan.observations[during]?.map(\.price) == [1_047])
        #expect(plan.observations[atClose] == nil)
    }

    @Test("Symbols missing from the data are reported, not guessed")
    func missingSymbols() {
        let plan = BarReplay.plan(trades: [
            ReplayTrade(id: UUID(), symbol: "UNLISTED", after: .distantPast),
            ReplayTrade(id: UUID(), symbol: "ALSOGONE", after: .distantPast),
        ], bars: bars, now: ist(20_261_129, 12))
        #expect(plan.observations.isEmpty)
        #expect(plan.missingSymbols == ["ALSOGONE", "UNLISTED"])
    }

    @Test("A bar for today seen before the close is stamped now, so the final close still counts later")
    func clampedToNow() {
        let id = UUID()
        let now = ist(20_261_127, 13)
        let plan = BarReplay.plan(
            trades: [ReplayTrade(id: id, symbol: "NAM-INDIA", after: ist(20_261_126, 16))], bars: bars, now: now
        )
        #expect(plan.observations[id]?.map(\.timestamp) == [now])
    }
}

@Suite("MarketSyncPolicy")
struct MarketSyncPolicyTests {
    @Test("Auto-sync runs at most once a day, after 17:30 IST")
    func oncePerDay() {
        #expect(MarketSyncPolicy.isAutoSyncDue(lastCheckedAt: nil, now: ist(20_261_127, 9)))
        // Checked yesterday evening: nothing new until today's 17:30.
        #expect(!MarketSyncPolicy.isAutoSyncDue(lastCheckedAt: ist(20_261_126, 18), now: ist(20_261_127, 17, 29)))
        #expect(MarketSyncPolicy.isAutoSyncDue(lastCheckedAt: ist(20_261_126, 18), now: ist(20_261_127, 17, 30)))
        // Checked this morning: due once the evening data is out; checked after 17:30: done for the day.
        #expect(MarketSyncPolicy.isAutoSyncDue(lastCheckedAt: ist(20_261_127, 10), now: ist(20_261_127, 18)))
        #expect(!MarketSyncPolicy.isAutoSyncDue(lastCheckedAt: ist(20_261_127, 18), now: ist(20_261_127, 23)))
    }
}

/// `MarketStore` with an injected dataset and an in-memory store — no network.
@MainActor
@Suite("MarketStore")
struct MarketStoreTests {
    @Test("Applying synced bars records new closes on open trades once, reports crossings, never closes")
    func applyBars() throws {
        let container = try ModelContainerFactory.make(inMemory: true)
        let context = container.mainContext
        try DataSeeder.seedIfNeeded(in: context)
        let ledger = TradeLedger(context: context)
        let suzlon = try ledger.open(TradeDraft(
            symbol: "SUZLON", patternType: "Bullish Hammer", entryPrice: 52.35,
            stopLoss: 51.15, targetPrice: 54.75, quantity: 100
        ))
        let namIndia = try ledger.open(TradeDraft(
            symbol: "NAM-INDIA", patternType: "Channel Ascending", entryPrice: 1_047, quantity: 9
        ))
        let unlisted = try ledger.open(TradeDraft(
            symbol: "UNLISTED", patternType: "Custom Setup", entryPrice: 10, quantity: 1
        ))

        // Trades open "now", so the bars are for the next three days (IST).
        let days = (1...3).map { MarketCalendar.day(of: MarketCalendar.calendar.date(byAdding: .day, value: $0, to: .now)!) }
        let store = MarketStore(service: nil, dataset: MarketDataset(bars: [
            "SUZLON": days.enumerated().map { index, day in
                DailyBar(date: day, open: 52.5, high: 53.5, low: index == 0 ? 51 : 52.2,
                         close: 52.8 + Double(index) / 10, volume: 1)
            },
            "NAM-INDIA": days.map { DailyBar(date: $0, open: 1_040, high: 1_060, low: 1_030, close: 1_047, volume: 1) },
        ], info: [:]))
        let later = MarketCalendar.calendar.date(byAdding: .day, value: 5, to: .now)!

        store.applyBars(context: context, now: later)
        #expect(suzlon.priceHistory.count == 4)
        #expect(Money.isApproximatelyEqual(suzlon.currentPrice, 53.0))
        #expect(namIndia.priceHistory.count == 4)
        #expect(unlisted.priceHistory.count == 1)
        #expect(store.missingSymbols == ["UNLISTED"])
        let update = try #require(store.update)
        #expect(update.tradesUpdated == 2 && update.closesRecorded == 6)
        #expect(update.latestDay == days[2])
        #expect(update.crossings.map(\.symbol) == ["SUZLON"])
        #expect(update.crossings.first?.alert == .stopLossHit)
        #expect(update.crossings.first?.level == 51.15)
        #expect(update.crossings.first?.day == days[0], "day 1's low ₹51 touched the ₹51.15 stop-loss")

        store.applyBars(context: context, now: later)
        #expect(suzlon.priceHistory.count == 4, "already-recorded bars are not recorded again")
        #expect(store.update?.closesRecorded == 6)
        #expect(suzlon.isOpen && namIndia.isOpen, "sync never closes a trade")
        withExtendedLifetime(container) {}
    }
}
