import SwiftData
import SwiftUI

/// One stock, opened from a watchlist or search (D21): latest close and change, **BUY** (and **SELL** when held — an
/// exit, D1), the watchlist toggle, daily chart, key figures and the positions held. A half-height sheet that expands.
struct InstrumentSheet: View {
    let symbol: String
    /// The watchlist the add / remove toggle works on.
    var list: Int = 1

    @Environment(MarketStore.self) private var market: MarketStore?
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \PaperTrade.entryDate, order: .reverse) private var trades: [PaperTrade]
    @Query private var watchlistItems: [WatchlistItem]

    @State private var buyDraft: TradeDraft?
    @State private var exitTrade: PaperTrade?
    @State private var holdingTrade: PaperTrade?
    @State private var isChoosingExit = false
    @State private var errorMessage: String?

    private var quote: MarketQuote? { market?.quote(for: symbol) }
    private var chartBars: [DailyBar] { market?.recentBars(for: symbol, limit: 120) ?? [] }
    /// About 52 weeks of trading days.
    private var yearBars: [DailyBar] { market?.recentBars(for: symbol, limit: 250) ?? [] }
    private var openTrades: [PaperTrade] { trades.filter { $0.isOpen && $0.symbol == symbol } }
    private var isInList: Bool { watchlistItems.contains { $0.listNumber == list && $0.symbol == symbol } }

    /// Entry / SL / target of the newest open position, for the chart.
    private var levels: [ChartLevel] {
        guard let trade = openTrades.first else { return [] }
        var levels = [ChartLevel(title: "Entry", price: trade.entryPrice, color: Theme.profit)]
        if let stopLoss = trade.stopLoss { levels.append(ChartLevel(title: "SL", price: stopLoss, color: Theme.loss)) }
        if let target = trade.targetPrice { levels.append(ChartLevel(title: "Target", price: target, color: Theme.target)) }
        return levels
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    actions
                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(Theme.loss)
                            .padding(.horizontal, Theme.Spacing.l)
                    }
                    if !chartBars.isEmpty { section("Daily · last \(chartBars.count) sessions") { chart } }
                    if let quote { section("Figures") { figures(quote) } }
                    if !openTrades.isEmpty { section("Your positions") { positions } }
                }
            }
            .background(Theme.canvas)
            .navigationTitle(symbol)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(item: $buyDraft) { draft in
                OrderSheet(draft: draft)
            }
            .sheet(item: $exitTrade) { trade in
                ExitOrderSheet(trade: trade)
            }
            .sheet(item: $holdingTrade) { trade in
                HoldingSheet(trade: trade)
            }
            .confirmationDialog("Exit which position?", isPresented: $isChoosingExit, titleVisibility: .visible) {
                ForEach(openTrades) { trade in
                    Button("\(INRFormat.quantity(trade.quantity)) @ \(INRFormat.currency(trade.entryPrice)) · \(trade.patternType)") {
                        exitTrade = trade
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    // MARK: Sections

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(spacing: Theme.Spacing.s) {
                Text(symbol)
                    .font(.title3.weight(.semibold))
                Badge(text: "NSE")
            }
            if let name = quote?.name {
                Text(name)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let quote {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
                    Text(INRFormat.currency(quote.close))
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(Theme.pnlColor(quote.change ?? 0))
                    if let change = quote.change, let percent = quote.changePercent {
                        Text("\(INRFormat.signedCurrency(change)) (\(INRFormat.signedPercent(percent)))")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .monospacedDigit()
                Text("Close · \(MarketCalendar.text(quote.date, withYear: true))\(quote.sector.map { " · \($0)" } ?? "")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("No synced prices for this symbol.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(Theme.Spacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var actions: some View {
        VStack(spacing: Theme.Spacing.m) {
            HStack(spacing: Theme.Spacing.m) {
                Button("BUY", action: buy)
                    .buttonStyle(.filled(Theme.buy))
                    .disabled(quote == nil && openTrades.isEmpty)
                if !openTrades.isEmpty {
                    Button("SELL") {
                        if openTrades.count == 1 { exitTrade = openTrades.first } else { isChoosingExit = true }
                    }
                    .buttonStyle(.filled(Theme.sell))
                }
            }
            Button(action: toggleWatchlist) {
                Label(isInList ? "In Watchlist \(list) — remove" : "Add to Watchlist \(list)",
                      systemImage: isInList ? "bookmark.fill" : "bookmark")
            }
            .buttonStyle(.outline(isInList ? Color.secondary : Theme.accent))
        }
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.bottom, Theme.Spacing.l)
    }

    private var chart: some View {
        CandleChartView(bars: chartBars, levels: levels)
            .frame(height: 260)
    }

    private func figures(_ quote: MarketQuote) -> some View {
        let last = chartBars.last
        let span = yearBars.count >= 250 ? "52-week" : "\(yearBars.count)-day"
        return Grid(alignment: .leading, horizontalSpacing: Theme.Spacing.l, verticalSpacing: Theme.Spacing.m) {
            if let last {
                GridRow {
                    figure("Open", INRFormat.currency(last.open))
                    figure("High", INRFormat.currency(last.high))
                    figure("Low", INRFormat.currency(last.low))
                }
                GridRow {
                    figure("Prev. close", quote.previousClose.map(INRFormat.currency) ?? "—")
                    figure("Volume", INRFormat.quantity(Int(last.volume)))
                    Color.clear.frame(height: 0)
                }
            }
            if let high = yearBars.map(\.high).max(), let low = yearBars.map(\.low).min() {
                GridRow {
                    figure("\(span) high", INRFormat.currency(high))
                    figure("\(span) low", INRFormat.currency(low))
                    Color.clear.frame(height: 0)
                }
            }
        }
    }

    private var positions: some View {
        VStack(spacing: 0) {
            ForEach(openTrades) { trade in
                Button {
                    holdingTrade = trade
                } label: {
                    HoldingRow(trade: trade)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Shows the holding")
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

    private func figure(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Actions

    private func buy() {
        let price = quote?.close ?? openTrades.first?.currentPrice
        guard let price else { return }
        let note = quote.map { "From the Watchlist · close \(MarketCalendar.text($0.date, withYear: true))" } ?? ""
        buyDraft = TradeDraft(symbol: symbol, patternType: PatternTag.customSetup.rawValue, entryPrice: price, notes: note)
    }

    private func toggleWatchlist() {
        let book = WatchlistBook(context: modelContext)
        do {
            if isInList { try book.remove(symbol, from: list) } else { try book.add(symbol, to: list) }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

#Preview {
    Color.clear
        .sheet(isPresented: .constant(true)) {
            InstrumentSheet(symbol: "SUZLON")
        }
        .environment(MarketStore.preview)
        .modelContainer(PreviewSampleData.shared)
}
