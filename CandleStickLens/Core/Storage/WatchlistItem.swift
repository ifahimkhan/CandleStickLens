import Foundation
import SwiftData

/// One stock in one of the numbered watchlists (D21).
///
/// Holds data only: `WatchlistBook` adds, removes and orders entries and keeps one per (symbol, list) — SwiftData's
/// compound `#Unique` needs iOS 18. Watchlists are not trading data, so Settings → Reset keeps them.
@Model
final class WatchlistItem {
    /// Normalized NSE symbol, e.g. `NAM-INDIA`.
    var symbol: String
    /// Which watchlist, 1…`WatchlistBook.listCount`.
    var listNumber: Int
    /// Order within the list, ascending.
    var position: Int
    var addedAt: Date

    init(symbol: String, listNumber: Int, position: Int, addedAt: Date = .now) {
        self.symbol = symbol
        self.listNumber = listNumber
        self.position = position
        self.addedAt = addedAt
    }
}
