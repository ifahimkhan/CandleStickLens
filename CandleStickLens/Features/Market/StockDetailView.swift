import SwiftData
import SwiftUI

/// One stock from the Market tab: latest close, daily candle chart, key figures, open positions in it, and a paper
/// buy at the latest close (no stop-loss or target unless the user adds them — D17).
struct StockDetailView: View {
    let symbol: String

    @Environment(MarketStore.self) private var market: MarketStore?
    @Query(sort: \PaperTrade.entryDate, order: .reverse) private var trades: [PaperTrade]
    @State private var draft: TradeDraft?
    @State private var selectedTrade: PaperTrade?

    private var quote: MarketQuote? { market?.quote(for: symbol) }
    private var chartBars: [DailyBar] { market?.recentBars(for: symbol, limit: 120) ?? [] }
    /// About 52 weeks of trading days.
    private var yearBars: [DailyBar] { market?.recentBars(for: symbol, limit: 250) ?? [] }
    private var openTrades: [PaperTrade] { trades.filter { $0.isOpen && $0.symbol == symbol } }

    /// Entry / SL / target of the newest open position, for the chart.
    private var levels: [ChartLevel] {
        guard let trade = openTrades.first else { return [] }
        var levels = [ChartLevel(title: "Entry", price: trade.entryPrice, color: Theme.profit)]
        if let stopLoss = trade.stopLoss { levels.append(ChartLevel(title: "SL", price: stopLoss, color: Theme.loss)) }
        if let target = trade.targetPrice { levels.append(ChartLevel(title: "Target", price: target, color: Theme.target)) }
        return levels
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                if let quote {
                    header(quote)
                    chartCard
                    figuresCard(quote)
                } else {
                    ContentUnavailableView(
                        "No prices for \(symbol)",
                        systemImage: "chart.bar.xaxis",
                        description: Text("This symbol isn't in the synced daily data.")
                    )
                }
                if !openTrades.isEmpty { positionsCard }
            }
            .padding(Theme.Spacing.l)
        }
        .background(Theme.canvas)
        .navigationTitle(symbol)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            if let quote { buyButton(quote) }
        }
        .sheet(item: $draft) { draft in
            TradeActionSheet(draft: draft)
        }
        .sheet(item: $selectedTrade) { trade in
            UpdatePriceSheet(trade: trade)
        }
    }

    private func header(_ quote: MarketQuote) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            if let name = quote.name {
                Text(name)
                    .font(.title3.weight(.semibold))
            }
            if let sector = quote.sector {
                Text(sector)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
                Text(INRFormat.currency(quote.close))
                    .font(.title.weight(.semibold))
                    .monospacedDigit()
                if let change = quote.change, let percent = quote.changePercent {
                    Text("\(INRFormat.signedCurrency(change)) (\(INRFormat.signedPercent(percent)))")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.pnlColor(change))
                }
            }
            Text("Close · \(MarketCalendar.text(quote.date, withYear: true))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var chartCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text("Daily · last \(chartBars.count) sessions")
                .font(.headline)
            CandleChartView(bars: chartBars, levels: levels)
                .frame(height: 260)
        }
        .flatCard()
    }

    private func figuresCard(_ quote: MarketQuote) -> some View {
        let last = chartBars.last
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text("Figures")
                .font(.headline)
            if let last {
                figureRow("Open", INRFormat.currency(last.open))
                figureRow("High", INRFormat.currency(last.high))
                figureRow("Low", INRFormat.currency(last.low))
                figureRow("Volume", INRFormat.quantity(Int(last.volume)))
            }
            if let previous = quote.previousClose {
                figureRow("Previous close", INRFormat.currency(previous))
            }
            if let high = yearBars.map(\.high).max(), let low = yearBars.map(\.low).min() {
                figureRow("\(yearBars.count >= 250 ? "52-week" : "\(yearBars.count)-day") high", INRFormat.currency(high))
                figureRow("\(yearBars.count >= 250 ? "52-week" : "\(yearBars.count)-day") low", INRFormat.currency(low))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .flatCard()
    }

    private var positionsCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text("Open positions")
                .font(.headline)
            ForEach(openTrades) { trade in
                Button {
                    selectedTrade = trade
                } label: {
                    TradeRowView(trade: trade)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Update the price or close the trade")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .flatCard()
    }

    private func buyButton(_ quote: MarketQuote) -> some View {
        Button {
            draft = TradeDraft(
                symbol: symbol,
                patternType: PatternTag.customSetup.rawValue,
                entryPrice: quote.close,
                notes: "From the Market tab · close \(MarketCalendar.text(quote.date, withYear: true))"
            )
        } label: {
            Text("Paper Trade at \(INRFormat.currency(quote.close))")
                .font(.headline)
                .monospacedDigit()
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: Theme.minTouch)
                .background(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous).fill(Theme.profit))
        }
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.vertical, Theme.Spacing.s)
        .background(Theme.canvas)
    }

    private func figureRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .monospacedDigit()
        }
        .font(.subheadline)
    }
}

#Preview {
    NavigationStack {
        StockDetailView(symbol: "SUZLON")
    }
    .environment(MarketStore.preview)
    .modelContainer(PreviewSampleData.shared)
}
