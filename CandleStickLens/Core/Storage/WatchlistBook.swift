import Foundation
import SwiftData

nonisolated enum WatchlistError: LocalizedError, Equatable {
    case invalidSymbol
    case full(list: Int)

    var errorDescription: String? {
        switch self {
        case .invalidSymbol:
            "That isn't an NSE symbol."
        case let .full(list):
            "Watchlist \(list) already has \(WatchlistBook.capacity) stocks. Remove one first."
        }
    }
}

/// The only code that changes watchlists: one entry per (symbol, list), at most `capacity` per list, kept in order.
struct WatchlistBook {
    nonisolated static let listCount = 5
    nonisolated static let capacity = 50
    nonisolated static var lists: ClosedRange<Int> { 1...listCount }

    let context: ModelContext

    /// Entries of `list`, in order.
    func items(in list: Int) throws -> [WatchlistItem] {
        try context.fetch(FetchDescriptor<WatchlistItem>(
            predicate: #Predicate { $0.listNumber == list },
            sortBy: [SortDescriptor(\.position), SortDescriptor(\.addedAt)]
        ))
    }

    func contains(_ symbol: String, in list: Int) throws -> Bool {
        let symbol = MarketSymbol.normalize(symbol)
        return try items(in: list).contains { $0.symbol == symbol }
    }

    /// Appends `symbol` to `list`. Returns `false` when it is already there.
    @discardableResult
    func add(_ symbol: String, to list: Int) throws -> Bool {
        let symbol = MarketSymbol.normalize(symbol)
        guard TradeDraft.isValidSymbol(symbol) else { throw WatchlistError.invalidSymbol }
        let existing = try items(in: list)
        guard !existing.contains(where: { $0.symbol == symbol }) else { return false }
        guard existing.count < Self.capacity else { throw WatchlistError.full(list: list) }
        context.insert(WatchlistItem(symbol: symbol, listNumber: list, position: (existing.map(\.position).max() ?? -1) + 1))
        try save()
        return true
    }

    func remove(_ symbol: String, from list: Int) throws {
        let symbol = MarketSymbol.normalize(symbol)
        for item in try items(in: list) where item.symbol == symbol {
            context.delete(item)
        }
        try save()
    }

    /// Moves entries the way `List.onMove` reports it (`destination` counts the original positions), then renumbers
    /// positions 0…n−1.
    func move(in list: Int, fromOffsets source: IndexSet, toOffset destination: Int) throws {
        var ordered = try items(in: list)
        let moving = source.filter { $0 < ordered.count }.map { ordered[$0] }
        for index in source.sorted(by: >) where index < ordered.count {
            ordered.remove(at: index)
        }
        let insertion = min(max(destination - source.filter { $0 < destination }.count, 0), ordered.count)
        ordered.insert(contentsOf: moving, at: insertion)
        for (index, item) in ordered.enumerated() {
            item.position = index
        }
        try save()
    }

    private func save() throws {
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }
}
