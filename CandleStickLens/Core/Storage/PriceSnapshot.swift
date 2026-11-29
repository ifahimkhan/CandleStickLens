import Foundation
import SwiftData

/// One recorded price (LTP) for a paper trade.
@Model
final class PriceSnapshot {
    var timestamp: Date
    var price: Double
    /// Inverse of `PaperTrade.priceHistory`; SwiftData sets it when the snapshot is appended.
    var trade: PaperTrade?

    init(price: Double, timestamp: Date = .now) {
        self.price = price
        self.timestamp = timestamp
    }
}
