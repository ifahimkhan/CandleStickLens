import Foundation
import SwiftData

/// Why a ledger operation was refused. Messages are user-facing.
nonisolated enum LedgerError: LocalizedError, Equatable {
    case walletMissing
    case riskProfileMissing
    case invalidSymbol
    case invalidLevels
    case invalidQuantity
    case insufficientCash(required: Double, available: Double)
    case invalidPrice
    case tradeNotOpen
    case invalidAmount

    var errorDescription: String? {
        switch self {
        case .walletMissing:
            "The virtual wallet is missing. Relaunch the app to recreate it."
        case .riskProfileMissing:
            "The risk profile is missing. Relaunch the app to recreate it."
        case .invalidSymbol:
            "Enter an NSE symbol or BSE code: 1–20 letters, digits, & or -."
        case .invalidLevels:
            "Stop-loss must be below entry, and target above entry."
        case .invalidQuantity:
            "Quantity must be at least 1 share."
        case let .insufficientCash(required, available):
            "This trade needs \(INRFormat.currency(required)), but only \(INRFormat.currency(available)) is available."
        case .invalidPrice:
            "Enter a price above ₹0."
        case .tradeNotOpen:
            "This trade is already closed."
        case .invalidAmount:
            "Enter an amount above ₹0."
        }
    }
}

/// Raised when a recorded price crosses one of the trade's levels.
nonisolated enum PriceAlert: Equatable, Sendable {
    case stopLossHit
    case targetHit

    /// Checks one price range against the levels that are set (D17): `low ≤ stop-loss` → `.stopLossHit`,
    /// `high ≥ target` → `.targetHit`. A manual LTP passes the same price as `low` and `high`; a daily bar passes
    /// its own low and high. When one bar spans both levels the order inside the bar is unknown, so the worse
    /// case — the stop-loss — is reported.
    static func evaluate(low: Double, high: Double, stopLoss: Double?, target: Double?) -> PriceAlert? {
        if let stopLoss, low <= stopLoss { return .stopLossHit }
        if let target, high >= target { return .targetHit }
        return nil
    }
}

/// One price to record for an open trade: a manual LTP (`low == high == price`) or a daily bar's close with the
/// bar's range.
nonisolated struct PriceObservation: Sendable, Equatable {
    var price: Double
    var low: Double
    var high: Double
    var timestamp: Date

    init(price: Double, low: Double? = nil, high: Double? = nil, timestamp: Date) {
        self.price = price
        self.low = low ?? price
        self.high = high ?? price
        self.timestamp = timestamp
    }
}

/// The first level crossing found while recording observations, with the observation that crossed.
nonisolated struct PriceCrossing: Sendable, Equatable {
    var alert: PriceAlert
    var observation: PriceObservation
}

/// The only code that changes `VirtualWallet` cash or capital, or a trade's lifecycle (status, exit, history).
///
/// Every operation validates fully before mutating, rounds amounts and prices to paise, and saves. If the save
/// fails, the operation is rolled back, so the wallet and trades are left unchanged.
struct TradeLedger {
    let context: ModelContext

    func wallet() throws -> VirtualWallet {
        var descriptor = FetchDescriptor<VirtualWallet>()
        descriptor.fetchLimit = 1
        guard let wallet = try context.fetch(descriptor).first else { throw LedgerError.walletMissing }
        return wallet
    }

    func riskProfile() throws -> UserRiskProfile {
        var descriptor = FetchDescriptor<UserRiskProfile>()
        descriptor.fetchLimit = 1
        guard let profile = try context.fetch(descriptor).first else { throw LedgerError.riskProfileMissing }
        return profile
    }

    /// Long-only levels (D1, D17): entry above zero; a stop-loss, when set, above zero and below entry; a target,
    /// when set, above entry. Pass paise-rounded prices.
    nonisolated static func levelsAreValid(entry: Double, stopLoss: Double?, target: Double?) -> Bool {
        guard entry.isFinite, entry > 0 else { return false }
        if let stopLoss, !(stopLoss.isFinite && stopLoss > 0 && stopLoss < entry) { return false }
        if let target, !(target.isFinite && target > entry) { return false }
        return true
    }

    /// Opens a long paper trade and deducts `quantity × entry` from available cash. Stop-loss and target are
    /// optional (D17).
    @discardableResult
    func open(_ draft: TradeDraft) throws -> PaperTrade {
        let symbol = TradeDraft.normalizedSymbol(draft.symbol)
        guard TradeDraft.isValidSymbol(symbol) else { throw LedgerError.invalidSymbol }

        let entry = Money.roundToPaise(draft.entryPrice)
        let stopLoss = draft.stopLoss.map(Money.roundToPaise)
        let target = draft.targetPrice.map(Money.roundToPaise)
        guard Self.levelsAreValid(entry: entry, stopLoss: stopLoss, target: target) else {
            throw LedgerError.invalidLevels
        }
        guard draft.quantity >= 1 else { throw LedgerError.invalidQuantity }

        let wallet = try wallet()
        let required = Money.roundToPaise(Double(draft.quantity) * entry)
        guard required <= wallet.availableCash else {
            throw LedgerError.insufficientCash(required: required, available: wallet.availableCash)
        }

        let trade = PaperTrade(
            symbol: symbol,
            patternType: draft.patternType,
            entryPrice: entry,
            stopLoss: stopLoss,
            targetPrice: target,
            quantity: draft.quantity,
            notes: draft.notes,
            chartImageData: draft.chartImageData
        )
        try commit {
            // Insert before linking the first snapshot: the verified order for the inverse and cascade rules.
            context.insert(trade)
            trade.priceHistory.append(PriceSnapshot(price: entry, timestamp: trade.entryDate))
            wallet.availableCash = PnLEngine.cashAfterOpening(
                cash: wallet.availableCash, quantity: draft.quantity, entryPrice: entry
            )
        }
        return trade
    }

    /// Records the latest LTP and reports whether it crossed a stop-loss or target that is set.
    @discardableResult
    func recordPrice(_ price: Double, for trade: PaperTrade, at date: Date = .now) throws -> PriceAlert? {
        try recordPrices([PriceObservation(price: price, timestamp: date)], for: trade)?.alert
    }

    /// Records several prices — e.g. the daily closes since the last sync — oldest first, in one save. Each adds a
    /// snapshot; the newest becomes the trade's current price. Returns the first observation that crossed a level
    /// (checked with its low and high), or `nil`. All-or-nothing: an invalid price records none of them.
    @discardableResult
    func recordPrices(_ observations: [PriceObservation], for trade: PaperTrade) throws -> PriceCrossing? {
        guard trade.isOpen else { throw LedgerError.tradeNotOpen }
        let rounded = observations
            .map { observation in
                PriceObservation(
                    price: Money.roundToPaise(observation.price),
                    low: Money.roundToPaise(observation.low),
                    high: Money.roundToPaise(observation.high),
                    timestamp: observation.timestamp
                )
            }
            .sorted { $0.timestamp < $1.timestamp }
        guard rounded.allSatisfy({ [$0.price, $0.low, $0.high].allSatisfy { $0.isFinite && $0 > 0 } }) else {
            throw LedgerError.invalidPrice
        }
        guard let newest = rounded.last else { return nil }

        try commit {
            for observation in rounded {
                trade.priceHistory.append(PriceSnapshot(price: observation.price, timestamp: observation.timestamp))
            }
            trade.currentPrice = newest.price
        }
        for observation in rounded {
            if let alert = PriceAlert.evaluate(
                low: observation.low, high: observation.high, stopLoss: trade.stopLoss, target: trade.targetPrice
            ) {
                return PriceCrossing(alert: alert, observation: observation)
            }
        }
        return nil
    }

    /// Closes an open trade at `exitPrice` and credits `quantity × exitPrice` back to available cash.
    func close(_ trade: PaperTrade, at exitPrice: Double, on date: Date = .now) throws {
        guard trade.isOpen else { throw LedgerError.tradeNotOpen }
        let exitPrice = Money.roundToPaise(exitPrice)
        guard exitPrice.isFinite, exitPrice > 0 else { throw LedgerError.invalidPrice }
        let wallet = try wallet()

        try commit {
            wallet.availableCash = PnLEngine.cashAfterClosing(
                cash: wallet.availableCash, quantity: trade.quantity, exitPrice: exitPrice
            )
            trade.exitPrice = exitPrice
            trade.exitDate = date
            trade.currentPrice = exitPrice
            trade.status = PnLEngine.closingStatus(entryPrice: trade.entryPrice, exitPrice: exitPrice)
            trade.priceHistory.append(PriceSnapshot(price: exitPrice, timestamp: date))
        }
    }

    /// Adds `amount` to both initial capital and available cash.
    func topUp(_ amount: Double) throws {
        let amount = Money.roundToPaise(amount)
        guard amount.isFinite, amount > 0 else { throw LedgerError.invalidAmount }
        let wallet = try wallet()

        try commit {
            wallet.initialCapital = Money.roundToPaise(wallet.initialCapital + amount)
            wallet.availableCash = Money.roundToPaise(wallet.availableCash + amount)
        }
    }

    /// Deletes every trade (their snapshots cascade) and restarts the wallet at `capital`.
    func reset(capital: Double) throws {
        let capital = Money.roundToPaise(capital)
        guard capital.isFinite, capital > 0 else { throw LedgerError.invalidAmount }
        let wallet = try wallet()
        let trades = try context.fetch(FetchDescriptor<PaperTrade>())

        try commit {
            // Per-object delete is the verified cascade path; batch `delete(model:)` is not used.
            for trade in trades {
                context.delete(trade)
            }
            wallet.initialCapital = capital
            wallet.availableCash = capital
        }
    }

    /// Applies `changes` and saves. Edits already pending in the context are saved first, so a failed save
    /// rolls back only this operation. All validation happens before this is called.
    private func commit(_ changes: () -> Void) throws {
        if context.hasChanges {
            try context.save()
        }
        changes()
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }
}
