import SwiftData
import SwiftUI

/// The exit order window: closes a whole open paper trade at the chosen price with a swipe (D20). Trades are
/// long-only (D1), so SELL always means exit. The swipe is the confirmation; `TradeLedger` credits the proceeds.
struct ExitOrderSheet: View {
    let trade: PaperTrade
    var onExited: () -> Void

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(MarketStore.self) private var market: MarketStore?
    @Query private var wallets: [VirtualWallet]

    @State private var priceText: String
    @State private var errorMessage: String?
    @State private var exits = 0
    @FocusState private var isEditing: Bool

    /// `price` pre-fills the exit price (e.g. the price that crossed a level); otherwise the trade's current price.
    init(trade: PaperTrade, price: Double? = nil, onExited: @escaping () -> Void = {}) {
        self.trade = trade
        self.onExited = onExited
        _priceText = State(initialValue: DecimalInput.text(price ?? trade.currentPrice))
    }

    private var exitPrice: Double? { DecimalInput.parse(priceText).flatMap { $0 > 0 ? Money.roundToPaise($0) : nil } }

    /// Realized P&L if the trade were closed at `exitPrice`.
    private var closePreview: Double? {
        guard let exitPrice else { return nil }
        let closed = TradeFigures(
            patternType: trade.patternType,
            status: PnLEngine.closingStatus(entryPrice: trade.entryPrice, exitPrice: exitPrice),
            entryPrice: trade.entryPrice,
            currentPrice: exitPrice,
            quantity: trade.quantity,
            exitPrice: exitPrice
        )
        return PnLEngine.realizedPnL(closed)
    }

    private var proceeds: Double? {
        exitPrice.map { PositionSizer.capitalRequired(quantity: trade.quantity, price: $0) }
    }

    private var quoteCaption: String {
        if let quote = market?.quote(for: trade.symbol) {
            return "Close \(MarketCalendar.text(quote.date)) \(INRFormat.currency(quote.close))"
        }
        return "LTP \(INRFormat.currency(trade.currentPrice))"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                    HStack(alignment: .top, spacing: Theme.Spacing.m) {
                        LabeledField(label: "Qty.") {
                            Text(INRFormat.quantity(trade.quantity))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        LabeledField(label: "Price", prefix: "₹", isFocused: isEditing, isInvalid: exitPrice == nil) {
                            TextField("0.00", text: $priceText)
                                .keyboardType(.decimalPad)
                                .focused($isEditing)
                        }
                    }
                    Text("Exit sells the whole position: \(INRFormat.quantity(trade.quantity)) shares bought at \(INRFormat.currency(trade.entryPrice)).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let closePreview {
                        HStack {
                            Text("Realized P&L")
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(INRFormat.signedCurrency(closePreview))
                                .monospacedDigit()
                                .foregroundStyle(Theme.pnlColor(closePreview))
                        }
                        .font(.subheadline.weight(.semibold))
                    }
                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(Theme.loss)
                    }
                }
                .padding(Theme.Spacing.l)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.canvas)
            .safeAreaInset(edge: .top, spacing: 0) { header }
            .safeAreaInset(edge: .bottom, spacing: 0) { footer }
            .toolbar(.hidden, for: .navigationBar)
            .sensoryFeedback(.success, trigger: exits)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
                Text("Sell \(trade.symbol)")
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text("× \(INRFormat.quantity(trade.quantity)) Qty")
                    .font(.subheadline)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Spacer()
                Button(isEditing ? "Done" : "Cancel") {
                    if isEditing { isEditing = false } else { dismiss() }
                }
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: Theme.minTouch)
            }
            HStack(spacing: Theme.Spacing.s) {
                Text("NSE")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.white.opacity(0.8), lineWidth: 1))
                Text(quoteCaption)
                    .font(.caption)
                    .monospacedDigit()
            }
        }
        .foregroundStyle(.white)
        .tint(.white)
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.top, Theme.Spacing.s)
        .padding(.bottom, Theme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.sell)
    }

    private var footer: some View {
        VStack(spacing: Theme.Spacing.m) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Proceeds")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(proceeds.map(INRFormat.currency) ?? "—")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Available")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(wallets.first.map { INRFormat.currency($0.availableCash) } ?? "—")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                }
            }
            SwipeToConfirm(title: "Swipe to sell", tint: Theme.sell, isEnabled: exitPrice != nil && trade.isOpen) {
                exit()
            }
        }
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.vertical, Theme.Spacing.m)
        .background(Theme.canvas)
        .overlay(alignment: .top) { Divider() }
    }

    private func exit() {
        guard let exitPrice else { return }
        isEditing = false
        do {
            try TradeLedger(context: modelContext).close(trade, at: exitPrice)
            errorMessage = nil
            exits += 1
            onExited()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

#Preview {
    ExitOrderSheet(trade: PreviewSampleData.sampleOpenTrade)
        .environment(MarketStore.preview)
        .modelContainer(PreviewSampleData.shared)
}
