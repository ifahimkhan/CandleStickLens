import Foundation
import SwiftData
import Testing
@testable import CandleStickLens

@MainActor
@Suite("WatchlistBook")
struct WatchlistBookTests {
    let container: ModelContainer
    let book: WatchlistBook

    init() throws {
        container = try ModelContainerFactory.make(inMemory: true)
        book = WatchlistBook(context: container.mainContext)
    }

    @Test("Adding keeps one entry per stock per list, in order; lists are independent")
    func add() throws {
        #expect(try book.add("nam-india.ns", to: 1))
        #expect(try book.add("SUZLON", to: 1))
        #expect(try book.add("NAM-INDIA", to: 1) == false, "already in watchlist 1")
        #expect(try book.add("NAM-INDIA", to: 2))
        #expect(try book.items(in: 1).map(\.symbol) == ["NAM-INDIA", "SUZLON"])
        #expect(try book.items(in: 2).map(\.symbol) == ["NAM-INDIA"])
        #expect(try book.contains("suzlon", in: 1))
        #expect(throws: WatchlistError.invalidSymbol) { try book.add("NOT VALID", to: 1) }
    }

    @Test("Remove and reorder")
    func removeAndMove() throws {
        for symbol in ["IRFC", "NHPC", "SUZLON"] { try book.add(symbol, to: 3) }
        try book.move(in: 3, fromOffsets: IndexSet(integer: 2), toOffset: 0)
        #expect(try book.items(in: 3).map(\.symbol) == ["SUZLON", "IRFC", "NHPC"])
        try book.remove("IRFC", from: 3)
        #expect(try book.items(in: 3).map(\.symbol) == ["SUZLON", "NHPC"])
        try book.add("IRFC", to: 3)
        #expect(try book.items(in: 3).map(\.symbol) == ["SUZLON", "NHPC", "IRFC"], "re-added stocks go last")
    }

    @Test("A watchlist holds at most 50 stocks")
    func capacity() throws {
        for index in 0..<WatchlistBook.capacity { try book.add("S\(index)", to: 1) }
        #expect(throws: WatchlistError.full(list: 1)) { try book.add("ONEMORE", to: 1) }
        #expect(try book.add("ONEMORE", to: 2), "other lists are unaffected")
    }

    @Test("Reset deletes trades but keeps watchlists (D21)")
    func resetKeepsWatchlists() throws {
        try DataSeeder.seedIfNeeded(in: container.mainContext)
        let ledger = TradeLedger(context: container.mainContext)
        try ledger.open(TradeDraft(symbol: "NAM-INDIA", patternType: "Channel Ascending", entryPrice: 1_047, quantity: 9))
        try book.add("NAM-INDIA", to: 1)
        try ledger.reset(capital: 100_000)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<PaperTrade>()) == 0)
        #expect(try book.items(in: 1).map(\.symbol) == ["NAM-INDIA"])
    }
}
