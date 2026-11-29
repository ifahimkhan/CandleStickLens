import Foundation

/// The hand-off from the Scanner, the Market tab and screener imports to `TradeLedger`. `patternType` is a
/// `PatternTag` raw value or a screener's pattern name, kept as a `String` so the trading layer never depends on
/// the Vision layer. Stop-loss and target are optional (D17).
nonisolated struct TradeDraft: Identifiable, Sendable, Equatable {
    var id: UUID
    var symbol: String
    var patternType: String
    var entryPrice: Double
    var stopLoss: Double?
    var targetPrice: Double?
    var quantity: Int
    var notes: String
    var chartImageData: Data?

    init(
        id: UUID = UUID(),
        symbol: String = "",
        patternType: String,
        entryPrice: Double,
        stopLoss: Double? = nil,
        targetPrice: Double? = nil,
        quantity: Int = 0,
        notes: String = "",
        chartImageData: Data? = nil
    ) {
        self.id = id
        self.symbol = symbol
        self.patternType = patternType
        self.entryPrice = entryPrice
        self.stopLoss = stopLoss
        self.targetPrice = targetPrice
        self.quantity = quantity
        self.notes = notes
        self.chartImageData = chartImageData
    }

    /// Trims whitespace and uppercases: `" suzlon "` → `"SUZLON"`.
    static func normalizedSymbol(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    /// NSE symbols (`SUZLON`, `M&M`, `BAJAJ-AUTO`) and BSE scrip codes (`500325`):
    /// 1–20 characters from A–Z, 0–9, `&` and `-`. Expects an already-normalized symbol.
    static func isValidSymbol(_ symbol: String) -> Bool {
        symbol.range(of: "^[A-Z0-9&-]{1,20}$", options: .regularExpression) != nil
    }
}
