import Foundation

/// One executed paper order for the Orders tab (D21) — derived from trades, never stored.
nonisolated struct PaperOrder: Sendable, Equatable, Identifiable {
    nonisolated enum Side: String, Sendable {
        case buy = "BUY"
        case sell = "SELL"
    }

    var tradeID: UUID
    var side: Side
    var symbol: String
    var patternType: String
    var quantity: Int
    var price: Double
    var date: Date

    var id: String { "\(tradeID.uuidString)-\(side.rawValue)" }
}

/// Derives the order history from trades: one BUY per trade at its entry, and one SELL per closed trade at its exit.
/// Manual LTP updates and synced closes are prices, not orders. Pure and deterministic.
nonisolated enum OrderBook {
    /// The trade fields orders need, as a value snapshot (like `TradeFigures`).
    nonisolated struct TradeRecord: Sendable, Equatable {
        var id: UUID
        var symbol: String
        var patternType: String
        var quantity: Int
        var entryPrice: Double
        var entryDate: Date
        var exitPrice: Double?
        var exitDate: Date?

        init(
            id: UUID,
            symbol: String,
            patternType: String,
            quantity: Int,
            entryPrice: Double,
            entryDate: Date,
            exitPrice: Double? = nil,
            exitDate: Date? = nil
        ) {
            self.id = id
            self.symbol = symbol
            self.patternType = patternType
            self.quantity = quantity
            self.entryPrice = entryPrice
            self.entryDate = entryDate
            self.exitPrice = exitPrice
            self.exitDate = exitDate
        }

        init(_ trade: PaperTrade) {
            self.init(
                id: trade.id,
                symbol: trade.symbol,
                patternType: trade.patternType,
                quantity: trade.quantity,
                entryPrice: trade.entryPrice,
                entryDate: trade.entryDate,
                exitPrice: trade.exitPrice,
                exitDate: trade.exitDate
            )
        }
    }

    /// Newest first; on the same instant a SELL sorts before its BUY.
    static func orders(from trades: [TradeRecord]) -> [PaperOrder] {
        var orders: [PaperOrder] = []
        for trade in trades {
            orders.append(PaperOrder(
                tradeID: trade.id, side: .buy, symbol: trade.symbol, patternType: trade.patternType,
                quantity: trade.quantity, price: trade.entryPrice, date: trade.entryDate
            ))
            if let exitPrice = trade.exitPrice, let exitDate = trade.exitDate {
                orders.append(PaperOrder(
                    tradeID: trade.id, side: .sell, symbol: trade.symbol, patternType: trade.patternType,
                    quantity: trade.quantity, price: exitPrice, date: exitDate
                ))
            }
        }
        return orders.sorted { lhs, rhs in
            if lhs.date != rhs.date { return lhs.date > rhs.date }
            return lhs.side == .sell && rhs.side == .buy
        }
    }
}
