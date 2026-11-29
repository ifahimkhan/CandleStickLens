import Foundation

/// What the replay needs to know about one open trade.
nonisolated struct ReplayTrade: Sendable, Equatable {
    var id: UUID
    var symbol: String
    /// Only bars that closed after this moment are new: the later of the entry date and the newest snapshot.
    var after: Date
}

/// The daily closes to record for each open trade.
nonisolated struct ReplayPlan: Sendable, Equatable {
    /// Trade id → observations, oldest first. Trades with nothing new are absent.
    var observations: [UUID: [PriceObservation]]
    /// Symbols of open trades that the market data doesn't cover, sorted.
    var missingSymbols: [String]
    /// Newest bar day included in the plan, `yyyymmdd`.
    var latestDay: Int?
}

/// Auto-update of open trades from synced daily bars (D16). Pure: SwiftData writes happen in `TradeLedger`.
nonisolated enum BarReplay {
    /// For each trade, every bar that closed after `trade.after`, oldest first — so days missed between syncs are
    /// replayed in order and their lows / highs checked against the levels. A bar is stamped with its 15:30 IST
    /// close, or with `now` if that is earlier (a bar for today seen before the close). Idempotent: once recorded,
    /// a bar is older than the newest snapshot and is not planned again.
    static func plan(trades: [ReplayTrade], bars: [String: [DailyBar]], now: Date) -> ReplayPlan {
        var observations: [UUID: [PriceObservation]] = [:]
        var missing = Set<String>()
        var latestDay: Int?

        for trade in trades {
            let symbol = MarketSymbol.normalize(trade.symbol)
            guard let series = bars[symbol], !series.isEmpty else {
                missing.insert(symbol)
                continue
            }
            let afterDay = MarketCalendar.day(of: trade.after)
            var newBars: [PriceObservation] = []
            for bar in series.reversed() {
                guard bar.date >= afterDay, let close = MarketCalendar.closeTime(of: bar.date) else { break }
                guard close > trade.after else { break }
                newBars.append(PriceObservation(
                    price: bar.close, low: bar.low, high: bar.high, timestamp: min(close, now)
                ))
                latestDay = max(latestDay ?? bar.date, bar.date)
            }
            if !newBars.isEmpty {
                observations[trade.id] = newBars.reversed()
            }
        }
        return ReplayPlan(observations: observations, missingSymbols: missing.sorted(), latestDay: latestDay)
    }
}
