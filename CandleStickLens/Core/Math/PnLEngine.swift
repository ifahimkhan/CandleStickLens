import Foundation

/// Value snapshot of a trade for P&L math, so `PnLEngine` stays free of SwiftData.
nonisolated struct TradeFigures: Sendable, Equatable {
    var patternType: String
    var status: TradeStatus
    var entryPrice: Double
    var currentPrice: Double
    var quantity: Int
    var exitPrice: Double?

    init(
        patternType: String,
        status: TradeStatus,
        entryPrice: Double,
        currentPrice: Double,
        quantity: Int,
        exitPrice: Double? = nil
    ) {
        self.patternType = patternType
        self.status = status
        self.entryPrice = entryPrice
        self.currentPrice = currentPrice
        self.quantity = quantity
        self.exitPrice = exitPrice
    }

    init(_ trade: PaperTrade) {
        self.init(
            patternType: trade.patternType,
            status: trade.status,
            entryPrice: trade.entryPrice,
            currentPrice: trade.currentPrice,
            quantity: trade.quantity,
            exitPrice: trade.exitPrice
        )
    }
}

/// Portfolio totals for the dashboard. Amounts are in paise; percentages in percent units.
nonisolated struct PortfolioSummary: Sendable, Equatable {
    /// Cash plus open positions at their current price.
    var equity: Double
    var availableCash: Double
    var realizedPnL: Double
    /// Realized P&L as a percentage of initial capital.
    var realizedPercentOfCapital: Double
    var unrealizedPnL: Double
    /// Unrealized P&L as a percentage of the open positions' cost; 0 with no open positions.
    var unrealizedPercentOfCost: Double
    /// `equity − initialCapital`, which equals realized + unrealized (no charges, D2).
    var totalPnL: Double
    var openCount: Int
    var closedCount: Int
    /// What the open positions cost: Σ quantity × entry, in paise ("Invested").
    var openCost: Double = 0
    /// The open positions at their current prices: Σ quantity × LTP, in paise ("Current").
    var marketValue: Double = 0
}

/// Win rate of the closed trades tagged with one pattern.
nonisolated struct PatternWinRate: Sendable, Equatable, Identifiable {
    var patternType: String
    var wins: Int
    var closed: Int
    /// Fraction of closed trades that were wins, 0…1.
    var rate: Double

    var id: String { patternType }
}

/// Pure cash and P&L math (CLAUDE.md → Domain Math). Long-only and without charges (D1, D2).
nonisolated enum PnLEngine {
    /// Cash after buying `quantity` shares: `paise(cash − paise(quantity × entryPrice))`.
    static func cashAfterOpening(cash: Double, quantity: Int, entryPrice: Double) -> Double {
        Money.roundToPaise(cash - Money.roundToPaise(Double(quantity) * entryPrice))
    }

    /// Cash after selling `quantity` shares: `paise(cash + paise(quantity × exitPrice))`.
    static func cashAfterClosing(cash: Double, quantity: Int, exitPrice: Double) -> Double {
        Money.roundToPaise(cash + Money.roundToPaise(Double(quantity) * exitPrice))
    }

    /// `(LTP − entry) × quantity` for an open trade, in paise; `nil` for closed trades.
    static func unrealizedPnL(_ trade: TradeFigures) -> Double? {
        guard trade.status == .open else { return nil }
        return Money.roundToPaise((trade.currentPrice - trade.entryPrice) * Double(trade.quantity))
    }

    /// `(LTP − entry) / entry × 100` for an open trade; `nil` for closed trades.
    static func unrealizedPercent(_ trade: TradeFigures) -> Double? {
        guard trade.status == .open, trade.entryPrice > 0 else { return nil }
        return (trade.currentPrice - trade.entryPrice) / trade.entryPrice * 100
    }

    /// `(exit − entry) × quantity` for a closed trade, in paise; `nil` for open trades.
    static func realizedPnL(_ trade: TradeFigures) -> Double? {
        guard trade.status != .open, let exitPrice = trade.exitPrice else { return nil }
        return Money.roundToPaise((exitPrice - trade.entryPrice) * Double(trade.quantity))
    }

    /// `(exit − entry) / entry × 100` for a closed trade; `nil` for open trades.
    static func realizedPercent(_ trade: TradeFigures) -> Double? {
        guard trade.status != .open, let exitPrice = trade.exitPrice, trade.entryPrice > 0 else { return nil }
        return (exitPrice - trade.entryPrice) / trade.entryPrice * 100
    }

    /// `.closedWin` only when the exit is above entry; a breakeven exit counts as a loss (D5).
    static func closingStatus(entryPrice: Double, exitPrice: Double) -> TradeStatus {
        exitPrice > entryPrice ? .closedWin : .closedLoss
    }

    static func summary(availableCash: Double, initialCapital: Double, trades: [TradeFigures]) -> PortfolioSummary {
        let open = trades.filter { $0.status == .open }
        let closed = trades.filter { $0.status != .open }

        let marketValue = open.reduce(0.0) { $0 + Double($1.quantity) * $1.currentPrice }
        let openCost = open.reduce(0.0) { $0 + Double($1.quantity) * $1.entryPrice }
        let unrealized = Money.roundToPaise(open.compactMap { unrealizedPnL($0) }.reduce(0, +))
        let realized = Money.roundToPaise(closed.compactMap { realizedPnL($0) }.reduce(0, +))
        let equity = Money.roundToPaise(availableCash + marketValue)

        return PortfolioSummary(
            equity: equity,
            availableCash: availableCash,
            realizedPnL: realized,
            realizedPercentOfCapital: initialCapital > 0 ? realized / initialCapital * 100 : 0,
            unrealizedPnL: unrealized,
            unrealizedPercentOfCost: openCost > 0 ? unrealized / openCost * 100 : 0,
            totalPnL: Money.roundToPaise(equity - initialCapital),
            openCount: open.count,
            closedCount: closed.count,
            openCost: Money.roundToPaise(openCost),
            marketValue: Money.roundToPaise(marketValue)
        )
    }

    /// Win rate per pattern over closed trades only, most-traded first, then by name.
    /// Patterns with no closed trades are omitted.
    static func winRates(_ trades: [TradeFigures]) -> [PatternWinRate] {
        let closedByPattern = Dictionary(grouping: trades.filter { $0.status != .open }, by: \.patternType)
        return closedByPattern
            .map { pattern, group in
                let wins = group.filter { $0.status == .closedWin }.count
                return PatternWinRate(
                    patternType: pattern,
                    wins: wins,
                    closed: group.count,
                    rate: Double(wins) / Double(group.count)
                )
            }
            .sorted { lhs, rhs in
                if lhs.closed != rhs.closed { return lhs.closed > rhs.closed }
                return lhs.patternType < rhs.patternType
            }
    }
}
