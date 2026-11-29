import PhotosUI
import SwiftData
import SwiftUI
import UIKit

/// Records a new LTP for an open trade — typed, or picked from prices read off a screenshot — warns when it crosses
/// a stop-loss or target that is set (D17), and closes the trade. Every change goes through `TradeLedger`.
struct UpdatePriceSheet: View {
    let trade: PaperTrade

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(MarketStore.self) private var market: MarketStore?

    @State private var ltpText: String
    @State private var exitText: String
    @State private var pickerItem: PhotosPickerItem?
    @State private var isReadingScreenshot = false
    @State private var candidates: [Double] = []
    @State private var screenshotMessage: String?
    @State private var crossing: Crossing?
    @State private var isShowingCrossing = false
    @State private var isConfirmingClose = false
    @State private var errorMessage: String?
    @State private var thumbnail: UIImage?
    @State private var saves = 0
    @FocusState private var isEditing: Bool

    init(trade: PaperTrade) {
        self.trade = trade
        _ltpText = State(initialValue: DecimalInput.text(trade.currentPrice))
        _exitText = State(initialValue: DecimalInput.text(trade.currentPrice))
    }

    private struct Crossing {
        let alert: PriceAlert
        let price: Double
    }

    // MARK: Derived values

    private var ltp: Double? { DecimalInput.parse(ltpText).flatMap { $0 > 0 ? $0 : nil } }
    private var exitPrice: Double? { DecimalInput.parse(exitText).flatMap { $0 > 0 ? $0 : nil } }
    private var figures: TradeFigures { TradeFigures(trade) }
    private var unrealized: Double { PnLEngine.unrealizedPnL(figures) ?? 0 }
    private var unrealizedPercent: Double { PnLEngine.unrealizedPercent(figures) ?? 0 }
    private var recentHistory: [PriceSnapshot] { Array(trade.sortedHistory.suffix(10).reversed()) }
    /// Synced daily bars for this symbol (D16); empty when the market data doesn't cover it.
    private var chartBars: [DailyBar] { market?.recentBars(for: trade.symbol, limit: 90) ?? [] }

    /// Entry plus the levels that are set (D17).
    private var chartLevels: [ChartLevel] {
        var levels = [ChartLevel(title: "Entry", price: trade.entryPrice, color: Theme.profit)]
        if let stopLoss = trade.stopLoss { levels.append(ChartLevel(title: "SL", price: stopLoss, color: Theme.loss)) }
        if let target = trade.targetPrice { levels.append(ChartLevel(title: "Target", price: target, color: Theme.target)) }
        return levels
    }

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

    private var crossingTitle: String {
        switch crossing?.alert {
        case .stopLossHit: "Stop-loss hit"
        case .targetHit: "Target reached"
        case nil: ""
        }
    }

    // MARK: Body

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    headerCard
                    if !chartBars.isEmpty { chartCard }
                    updateCard
                    closeCard
                    if !recentHistory.isEmpty { historyCard }
                }
                .padding(Theme.Spacing.l)
            }
            .background(Theme.canvas)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(trade.symbol)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { isEditing = false }
                }
            }
            .task { thumbnail = trade.chartImageData.flatMap { UIImage(data: $0) } }
            // Re-runs for each picked screenshot and is cancelled when the sheet goes away.
            .task(id: pickerItem) { await readScreenshot() }
            .sensoryFeedback(.success, trigger: saves)
            .alert(crossingTitle, isPresented: $isShowingCrossing, presenting: crossing) { crossing in
                Button("Close at \(INRFormat.currency(crossing.price))", role: .destructive) {
                    close(at: crossing.price)
                }
                Button("Keep Open", role: .cancel) {}
            } message: { crossing in
                Text(crossingMessage(crossing))
            }
            .confirmationDialog("Close \(trade.symbol)?", isPresented: $isConfirmingClose, titleVisibility: .visible) {
                if let exitPrice {
                    Button("Close at \(INRFormat.currency(exitPrice))", role: .destructive) { close(at: exitPrice) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                if let closePreview {
                    Text("Realized P&L \(INRFormat.signedCurrency(closePreview)).")
                }
            }
        }
    }

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text(trade.symbol)
                        .font(.title3.weight(.semibold))
                    Text("\(trade.patternType) · \(INRFormat.quantity(trade.quantity)) shares")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: Theme.Spacing.xs) {
                    Text("LTP \(INRFormat.currency(trade.currentPrice))")
                        .font(.headline)
                        .monospacedDigit()
                    Text("\(INRFormat.signedCurrency(unrealized)) (\(INRFormat.signedPercent(unrealizedPercent)))")
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(Theme.pnlColor(unrealized))
                }
            }
            HStack {
                level("Entry", trade.entryPrice, tint: Theme.profit)
                Spacer()
                level("Stop-loss", trade.stopLoss, tint: Theme.loss)
                Spacer()
                level("Target", trade.targetPrice, tint: Theme.target)
            }
            if let thumbnail {
                Image(uiImage: thumbnail)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 180)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Theme.border, lineWidth: Theme.borderWidth)
                    )
                    .accessibilityLabel("Chart screenshot")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .flatCard()
    }

    private var chartCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack(alignment: .firstTextBaseline) {
                Text("Daily chart")
                    .font(.headline)
                Spacer()
                if let quote = market?.quote(for: trade.symbol) {
                    Text("Close \(MarketCalendar.text(quote.date)) · \(INRFormat.currency(quote.close))")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            CandleChartView(bars: chartBars, levels: chartLevels)
                .frame(height: 220)
        }
        .flatCard()
    }

    private var updateCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Text("Update LTP")
                .font(.headline)
            HStack(spacing: Theme.Spacing.s) {
                priceInput("Latest traded price", text: $ltpText)
                Button("Save LTP", action: saveLTP)
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.target)
                    .disabled(ltp == nil)
            }
            PhotosPicker(selection: $pickerItem, matching: .images) {
                Label("Import Screenshot", systemImage: "photo.on.rectangle")
            }
            if isReadingScreenshot {
                ProgressView("Reading prices…")
            }
            if !candidates.isEmpty {
                Text("Tap a price to use it")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Theme.Spacing.s) {
                        ForEach(candidates, id: \.self) { price in
                            Button {
                                ltpText = DecimalInput.text(price)
                            } label: {
                                Pill(text: INRFormat.currency(price), tint: Theme.target)
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Fills the LTP field")
                        }
                    }
                }
            }
            if let screenshotMessage {
                Text(screenshotMessage)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(Theme.loss)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .flatCard()
    }

    private var closeCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Text("Close trade")
                .font(.headline)
            priceInput("Exit price", text: $exitText)
            if let closePreview {
                HStack {
                    Text("Realized P&L")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(INRFormat.signedCurrency(closePreview))
                        .monospacedDigit()
                        .foregroundStyle(Theme.pnlColor(closePreview))
                }
                .font(.subheadline)
            }
            Button {
                isEditing = false
                isConfirmingClose = true
            } label: {
                Text(exitPrice.map { "Close Trade at \(INRFormat.currency($0))" } ?? "Close Trade")
                    .font(.headline)
                    .monospacedDigit()
                    .foregroundStyle(exitPrice == nil ? Color.secondary : Theme.loss)
                    .frame(maxWidth: .infinity, minHeight: Theme.minTouch)
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                            .strokeBorder(exitPrice == nil ? Theme.border : Theme.loss, lineWidth: 1.5)
                    )
            }
            .disabled(exitPrice == nil)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .flatCard()
    }

    private var historyCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text("Price history")
                .font(.headline)
            ForEach(recentHistory) { snapshot in
                HStack {
                    Text(snapshot.timestamp, format: .dateTime.day().month(.abbreviated).hour().minute())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(INRFormat.currency(snapshot.price))
                        .monospacedDigit()
                }
                .font(.subheadline)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .flatCard()
    }

    // MARK: Pieces

    /// A level column; "—" when the level is not set (D17).
    private func level(_ title: String, _ price: Double?, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(tint)
            Text(price.map(INRFormat.currency) ?? "—")
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(price == nil ? .secondary : .primary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(price.map { "\(title) \(INRFormat.currency($0))" } ?? "\(title) not set")
    }

    private func priceInput(_ placeholder: String, text: Binding<String>) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            Text("₹")
                .foregroundStyle(.secondary)
            TextField(placeholder, text: text)
                .keyboardType(.decimalPad)
                .monospacedDigit()
                .focused($isEditing)
        }
        .padding(.horizontal, Theme.Spacing.m)
        .frame(minHeight: Theme.minTouch)
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: Theme.borderWidth)
        )
    }

    private func crossingMessage(_ crossing: Crossing) -> String {
        switch crossing.alert {
        case .stopLossHit:
            "LTP \(INRFormat.currency(crossing.price)) crossed SL \(trade.stopLoss.map(INRFormat.currency) ?? "—")."
        case .targetHit:
            "LTP \(INRFormat.currency(crossing.price)) crossed target \(trade.targetPrice.map(INRFormat.currency) ?? "—")."
        }
    }

    // MARK: Actions

    private func saveLTP() {
        guard let ltp else { return }
        isEditing = false
        do {
            let alert = try TradeLedger(context: modelContext).recordPrice(ltp, for: trade)
            errorMessage = nil
            saves += 1
            ltpText = DecimalInput.text(trade.currentPrice)
            exitText = DecimalInput.text(trade.currentPrice)
            if let alert {
                crossing = Crossing(alert: alert, price: trade.currentPrice)
                isShowingCrossing = true
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func close(at price: Double) {
        do {
            try TradeLedger(context: modelContext).close(trade, at: price)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// OCRs the picked screenshot into tappable price candidates. Never fills or saves a price by itself.
    private func readScreenshot() async {
        guard let pickerItem else { return }
        isReadingScreenshot = true
        candidates = []
        screenshotMessage = nil
        defer { isReadingScreenshot = false }
        do {
            guard let data = try await pickerItem.loadTransferable(type: Data.self) else {
                throw VisionPipelineError.unreadableImage
            }
            let chart = try await ImagePreprocessor.decode(data)
            let found = try await PriceAxisOCR().priceCandidates(in: chart.ocrImage, near: trade.currentPrice)
            candidates = found
            screenshotMessage = found.isEmpty ? "No prices found — type the LTP." : nil
        } catch is CancellationError {
            // The sheet closed or another screenshot was picked.
        } catch {
            screenshotMessage = error.localizedDescription
        }
    }
}

#Preview {
    UpdatePriceSheet(trade: PreviewSampleData.sampleOpenTrade)
        .environment(MarketStore.preview)
        .modelContainer(PreviewSampleData.shared)
}
