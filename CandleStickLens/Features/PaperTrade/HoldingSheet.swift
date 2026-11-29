import PhotosUI
import SwiftData
import SwiftUI
import UIKit

/// One open holding: position figures, levels, daily chart, a manual LTP (typed, or picked from prices read off a
/// screenshot — never applied by itself) with stop-loss / target warnings (D17), and the price log. **Exit** opens
/// the sell window and **Add** the buy window. Every change goes through `TradeLedger`.
struct HoldingSheet: View {
    let trade: PaperTrade

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(MarketStore.self) private var market: MarketStore?

    @State private var ltpText: String
    @State private var pickerItem: PhotosPickerItem?
    @State private var isReadingScreenshot = false
    @State private var candidates: [Double] = []
    @State private var screenshotMessage: String?
    @State private var crossing: Crossing?
    @State private var isShowingCrossing = false
    @State private var errorMessage: String?
    @State private var thumbnail: UIImage?
    @State private var saves = 0
    @State private var exitRequest: ExitRequest?
    @State private var addDraft: TradeDraft?
    @FocusState private var isEditing: Bool

    init(trade: PaperTrade) {
        self.trade = trade
        _ltpText = State(initialValue: DecimalInput.text(trade.currentPrice))
    }

    private struct Crossing {
        let alert: PriceAlert
        let price: Double
    }

    /// Opens the exit window, optionally at a given price.
    private struct ExitRequest: Identifiable {
        let id = UUID()
        let price: Double?
    }

    // MARK: Derived values

    private var ltp: Double? { DecimalInput.parse(ltpText).flatMap { $0 > 0 ? $0 : nil } }
    private var figures: TradeFigures { TradeFigures(trade) }
    private var unrealized: Double { PnLEngine.unrealizedPnL(figures) ?? 0 }
    private var unrealizedPercent: Double { PnLEngine.unrealizedPercent(figures) ?? 0 }
    private var invested: Double { PositionSizer.capitalRequired(quantity: trade.quantity, price: trade.entryPrice) }
    private var current: Double { PositionSizer.capitalRequired(quantity: trade.quantity, price: trade.currentPrice) }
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
                VStack(alignment: .leading, spacing: 0) {
                    summary
                    actions
                    if !chartBars.isEmpty { section("Daily chart") { chartContent } }
                    section("Update price") { updateContent }
                    if !recentHistory.isEmpty { section("Price log") { historyContent } }
                    if let thumbnail { section("Chart screenshot") { screenshot(thumbnail) } }
                }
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
                Button("Exit at \(INRFormat.currency(crossing.price))") {
                    exitRequest = ExitRequest(price: crossing.price)
                }
                Button("Keep Open", role: .cancel) {}
            } message: { crossing in
                Text(crossingMessage(crossing))
            }
            .sheet(item: $exitRequest) { request in
                ExitOrderSheet(trade: trade, price: request.price, onExited: { dismiss() })
            }
            .sheet(item: $addDraft) { draft in
                OrderSheet(draft: draft)
            }
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: Theme.Spacing.s) {
                        Text(trade.symbol)
                            .font(.title3.weight(.semibold))
                        Badge(text: "NSE")
                    }
                    Text("\(trade.patternType) · CNC")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(INRFormat.signedCurrency(unrealized))
                        .font(.title3.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.pnlColor(unrealized))
                    Text(INRFormat.signedPercent(unrealizedPercent))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(Theme.pnlColor(unrealized))
                }
            }
            Grid(alignment: .leading, horizontalSpacing: Theme.Spacing.l, verticalSpacing: Theme.Spacing.s) {
                GridRow {
                    figure("Qty.", INRFormat.quantity(trade.quantity))
                    figure("Avg. price", INRFormat.currency(trade.entryPrice))
                    figure("LTP", INRFormat.currency(trade.currentPrice))
                }
                GridRow {
                    figure("Invested", INRFormat.currency(invested))
                    figure("Current", INRFormat.currency(current))
                    figure("Bought", trade.entryDate.formatted(.dateTime.day().month(.abbreviated)))
                }
                GridRow {
                    figure("Stop-loss", trade.stopLoss.map(INRFormat.currency) ?? "—", tint: Theme.loss)
                    figure("Target", trade.targetPrice.map(INRFormat.currency) ?? "—", tint: Theme.target)
                    Color.clear.frame(height: 0)
                }
            }
        }
        .padding(Theme.Spacing.l)
    }

    private var actions: some View {
        HStack(spacing: Theme.Spacing.m) {
            Button("EXIT") { exitRequest = ExitRequest(price: nil) }
                .buttonStyle(.filled(Theme.sell))
            Button("ADD") {
                let price = market?.quote(for: trade.symbol)?.close ?? trade.currentPrice
                addDraft = TradeDraft(symbol: trade.symbol, patternType: trade.patternType, entryPrice: price,
                                      notes: "Added to \(trade.symbol)")
            }
            .buttonStyle(.filled(Theme.buy))
        }
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.bottom, Theme.Spacing.l)
    }

    private var chartContent: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            if let quote = market?.quote(for: trade.symbol) {
                Text("Close \(MarketCalendar.text(quote.date)) · \(INRFormat.currency(quote.close))")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            CandleChartView(bars: chartBars, levels: chartLevels)
                .frame(height: 220)
        }
    }

    private var updateContent: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            HStack(alignment: .bottom, spacing: Theme.Spacing.s) {
                LabeledField(label: "Latest traded price", prefix: "₹", isFocused: isEditing) {
                    TextField("0.00", text: $ltpText)
                        .keyboardType(.decimalPad)
                        .focused($isEditing)
                }
                Button("Save", action: saveLTP)
                    .buttonStyle(.outline(fullWidth: false))
                    .disabled(ltp == nil)
            }
            PhotosPicker(selection: $pickerItem, matching: .images) {
                Label("Read price from a screenshot", systemImage: "photo.on.rectangle")
                    .font(.subheadline)
                    .frame(minHeight: Theme.minTouch)
            }
            .tint(Theme.accent)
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
                                Pill(text: INRFormat.currency(price), tint: Theme.accent)
                            }
                            .buttonStyle(.plain)
                            .frame(minHeight: Theme.minTouch)
                            .accessibilityHint("Fills the price field")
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
    }

    private var historyContent: some View {
        VStack(spacing: 0) {
            ForEach(recentHistory) { snapshot in
                HStack {
                    Text(snapshot.timestamp, format: .dateTime.day().month(.abbreviated).hour().minute())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(INRFormat.currency(snapshot.price))
                        .monospacedDigit()
                }
                .font(.subheadline)
                .frame(minHeight: 36)
                Divider()
            }
        }
    }

    // MARK: Pieces

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Text(title)
                .font(.subheadline.weight(.semibold))
            content()
        }
        .padding(Theme.Spacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { Divider() }
    }

    private func figure(_ title: String, _ value: String, tint: Color? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(tint ?? .secondary)
            Text(value)
                .font(.subheadline)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .foregroundStyle(value == "—" ? .secondary : .primary)
        }
        .accessibilityElement(children: .combine)
    }

    private func screenshot(_ image: UIImage) -> some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFit()
            .frame(maxWidth: .infinity, maxHeight: 220)
            .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: Theme.borderWidth)
            )
            .accessibilityLabel("Chart screenshot")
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
            if let alert {
                crossing = Crossing(alert: alert, price: trade.currentPrice)
                isShowingCrossing = true
            }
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
    HoldingSheet(trade: PreviewSampleData.sampleOpenTrade)
        .environment(MarketStore.preview)
        .modelContainer(PreviewSampleData.shared)
}
