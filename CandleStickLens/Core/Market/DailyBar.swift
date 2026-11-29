import Foundation

/// One daily OHLCV candle. `date` is the NSE trading day as `yyyymmdd` (`20261127`): cheap to parse, compare and
/// keep for ~4 lakh bars. Convert to `Date` (`MarketCalendar.closeTime`) only for bars that are shown or recorded.
nonisolated struct DailyBar: Sendable, Equatable, Hashable {
    var date: Int
    var open: Double
    var high: Double
    var low: Double
    var close: Double
    var volume: Double
}
