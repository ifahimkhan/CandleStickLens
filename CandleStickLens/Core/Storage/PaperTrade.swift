import Foundation
import SwiftData

/// Lifecycle state of a paper trade, persisted as `PaperTrade.statusRaw` (decision D6).
nonisolated enum TradeStatus: String, Codable, CaseIterable, Sendable {
    case open, closedWin, closedLoss

    var displayName: String {
        switch self {
        case .open: "Open"
        case .closedWin: "Win"
        case .closedLoss: "Loss"
        }
    }
}

/// A manually tracked, long-only paper trade.
///
/// Holds data only: validation, cash math and status transitions live in `TradeLedger`.
@Model
final class PaperTrade {
    @Attribute(.unique) var id: UUID
    var symbol: String
    var patternType: String
    var entryPrice: Double
    /// Optional (D17): screener buys and plain paper buys have no levels. Alerts fire only for levels that are set.
    var stopLoss: Double?
    var targetPrice: Double?
    var currentPrice: Double
    var quantity: Int
    /// Persisted `TradeStatus.rawValue`. In `#Predicate`, compare this to a captured local constant —
    /// never the `status` enum.
    var statusRaw: String
    var entryDate: Date
    var exitDate: Date?
    var exitPrice: Double?
    var notes: String
    @Attribute(.externalStorage) var chartImageData: Data?
    @Relationship(deleteRule: .cascade, inverse: \PriceSnapshot.trade)
    var priceHistory: [PriceSnapshot] = []

    init(
        symbol: String,
        patternType: String,
        entryPrice: Double,
        stopLoss: Double? = nil,
        targetPrice: Double? = nil,
        quantity: Int,
        notes: String = "",
        chartImageData: Data? = nil,
        entryDate: Date = .now
    ) {
        self.id = UUID()
        self.symbol = symbol
        self.patternType = patternType
        self.entryPrice = entryPrice
        self.stopLoss = stopLoss
        self.targetPrice = targetPrice
        self.currentPrice = entryPrice
        self.quantity = quantity
        self.statusRaw = TradeStatus.open.rawValue
        self.entryDate = entryDate
        self.exitDate = nil
        self.exitPrice = nil
        self.notes = notes
        self.chartImageData = chartImageData
    }

    /// Typed view of `statusRaw`; an unknown raw value reads as `.open`.
    var status: TradeStatus {
        get { TradeStatus(rawValue: statusRaw) ?? .open }
        set { statusRaw = newValue.rawValue }
    }

    var isOpen: Bool { status == .open }

    /// Price history oldest → newest. SwiftData relationship arrays are unordered.
    var sortedHistory: [PriceSnapshot] {
        priceHistory.sorted { $0.timestamp < $1.timestamp }
    }
}
