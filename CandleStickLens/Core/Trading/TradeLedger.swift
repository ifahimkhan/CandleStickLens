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

/// Raised when a recorded LTP crosses one of the trade's levels.
nonisolated enum PriceAlert: Equatable, Sendable {
    case stopLossHit
    case targetHit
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

    /// Opens a long paper trade and deducts `quantity × entry` from available cash.
    @discardableResult
    func open(_ draft: TradeDraft) throws -> PaperTrade {
        let symbol = TradeDraft.normalizedSymbol(draft.symbol)
        guard TradeDraft.isValidSymbol(symbol) else { throw LedgerError.invalidSymbol }

        let entry = Money.roundToPaise(draft.entryPrice)
        let stopLoss = Money.roundToPaise(draft.stopLoss)
        let target = Money.roundToPaise(draft.targetPrice)
        guard [entry, stopLoss, target].allSatisfy({ $0.isFinite && $0 > 0 }),
              stopLoss < entry, entry < target
        else { throw LedgerError.invalidLevels }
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

    /// Records the latest LTP and reports whether it crossed the stop-loss or the target.
    @discardableResult
    func recordPrice(_ price: Double, for trade: PaperTrade, at date: Date = .now) throws -> PriceAlert? {
        guard trade.isOpen else { throw LedgerError.tradeNotOpen }
        let price = Money.roundToPaise(price)
        guard price.isFinite, price > 0 else { throw LedgerError.invalidPrice }

        try commit {
            trade.currentPrice = price
            trade.priceHistory.append(PriceSnapshot(price: price, timestamp: date))
        }
        if price <= trade.stopLoss { return .stopLossHit }
        if price >= trade.targetPrice { return .targetHit }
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
