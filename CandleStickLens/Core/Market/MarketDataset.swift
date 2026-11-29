import Foundation

/// A company's name and sector from the names file.
nonisolated struct StockInfo: Sendable, Equatable {
    var name: String
    var sector: String?
}

/// The latest daily close of one symbol and its change from the previous close.
nonisolated struct MarketQuote: Sendable, Equatable, Identifiable {
    var symbol: String
    var name: String?
    var sector: String?
    /// Trading day of `close`, `yyyymmdd`.
    var date: Int
    var close: Double
    var previousClose: Double?

    var id: String { symbol }

    var change: Double? { previousClose.map { Money.roundToPaise(close - $0) } }

    /// `(close − previous) / previous × 100`, percent units.
    var changePercent: Double? {
        guard let previousClose, previousClose > 0 else { return nil }
        return (close - previousClose) / previousClose * 100
    }
}

/// Everything parsed from the synced files: bars per symbol (oldest → newest), names, and derived quotes.
nonisolated struct MarketDataset: Sendable, Equatable {
    let bars: [String: [DailyBar]]
    let info: [String: StockInfo]
    /// One quote per symbol with bars, sorted by symbol.
    let quotes: [MarketQuote]
    /// Newest bar date across all symbols, `yyyymmdd`.
    let latestDate: Int?

    init(bars: [String: [DailyBar]], info: [String: StockInfo]) {
        self.bars = bars
        self.info = info
        self.quotes = bars
            .compactMap { symbol, bars -> MarketQuote? in
                guard let last = bars.last else { return nil }
                return MarketQuote(
                    symbol: symbol,
                    name: info[symbol]?.name,
                    sector: info[symbol]?.sector,
                    date: last.date,
                    close: last.close,
                    previousClose: bars.count >= 2 ? bars[bars.count - 2].close : nil
                )
            }
            .sorted { $0.symbol < $1.symbol }
        self.latestDate = quotes.map(\.date).max()
    }

    func quote(for symbol: String) -> MarketQuote? {
        let symbol = MarketSymbol.normalize(symbol)
        guard let last = bars[symbol]?.last, let series = bars[symbol] else { return nil }
        return MarketQuote(
            symbol: symbol,
            name: info[symbol]?.name,
            sector: info[symbol]?.sector,
            date: last.date,
            close: last.close,
            previousClose: series.count >= 2 ? series[series.count - 2].close : nil
        )
    }

    /// The newest `limit` bars of `symbol`, oldest first.
    func recentBars(for symbol: String, limit: Int) -> [DailyBar] {
        Array((bars[MarketSymbol.normalize(symbol)] ?? []).suffix(limit))
    }
}
