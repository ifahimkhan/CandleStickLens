import Foundation

/// Deterministic market data for previews, render checks and tests: 120 weekday bars per symbol ending Friday
/// 27 Nov 2026, each series closing at the `PreviewSampleData` LTP (SUZLON ₹53.00, BHARATBIJ ₹3,150 …) plus
/// NAM-INDIA at ₹1,047 for screener previews. Compiled in all configurations, like `PreviewSampleData`.
nonisolated enum PreviewMarketData {
    static let lastDay = 20_261_127
    static let barCount = 120

    static let stocks: [(symbol: String, name: String, sector: String, close: Double)] = [
        ("BERGEPAINT", "Berger Paints India Ltd", "Consumer Durables", 500),
        ("BHARATBIJ", "Bharat Bijlee Ltd", "Capital Goods", 3_150),
        ("IRFC", "Indian Railway Finance Corporation Ltd", "Financial Services", 143.75),
        ("NAM-INDIA", "Nippon Life India Asset Management Ltd", "Financial Services", 1_047),
        ("NHPC", "NHPC Ltd", "Power", 83),
        ("SUZLON", "Suzlon Energy Ltd", "Capital Goods", 53),
    ]

    static let dataset: MarketDataset = {
        let days = weekdays(endingAt: lastDay, count: barCount)
        var bars: [String: [DailyBar]] = [:]
        var info: [String: StockInfo] = [:]
        for (index, stock) in stocks.enumerated() {
            bars[stock.symbol] = series(days: days, lastClose: stock.close, seed: UInt64(index + 1))
            info[stock.symbol] = StockInfo(name: stock.name, sector: stock.sector)
        }
        return MarketDataset(bars: bars, info: info)
    }()

    /// `count` Monday–Friday days ending at `day`, oldest first.
    static func weekdays(endingAt day: Int, count: Int) -> [Int] {
        let calendar = MarketCalendar.calendar
        guard var date = MarketCalendar.closeTime(of: day) else { return [] }
        var days: [Int] = []
        while days.count < count {
            let weekday = calendar.component(.weekday, from: date) // 1 = Sunday, 7 = Saturday
            if weekday != 1, weekday != 7 { days.append(MarketCalendar.day(of: date)) }
            date = calendar.date(byAdding: .day, value: -1, to: date) ?? date
        }
        return days.reversed()
    }

    /// A gently rising random walk that ends exactly at `lastClose`, prices on the ₹0.05 tick.
    private static func series(days: [Int], lastClose: Double, seed: UInt64) -> [DailyBar] {
        var state = seed &* 0x9E37_79B9_7F4A_7C15
        func random() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(state >> 11) / Double(UInt64(1) << 53)
        }
        var bars: [DailyBar] = []
        var close = lastClose
        for day in days.reversed() {
            let open = close * (1 + (random() - 0.55) * 0.03)
            let high = max(open, close) * (1 + random() * 0.012)
            let low = min(open, close) * (1 - random() * 0.012)
            bars.append(DailyBar(
                date: day, open: Money.snap(open), high: Money.snap(high), low: Money.snap(low),
                close: Money.snap(close), volume: (200_000 + random() * 800_000).rounded()
            ))
            close = open * (1 + (random() - 0.5) * 0.01)
        }
        return bars.reversed()
    }
}
