import SwiftData
import SwiftUI

/// Portfolio tab (D21): **Holdings** (open trades, one row per trade) and **Closed** trades, broker style (D20).
/// A summary card shows invested, current value and P&L, with funds below it; closed trades show realized P&L and the
/// win rate per pattern. Holdings open the holding sheet. Screener CSVs can be imported from the toolbar (D19).
struct PortfolioView: View {
    @Environment(MarketStore.self) private var market: MarketStore?
    @Query private var wallets: [VirtualWallet]
    @Query(sort: \PaperTrade.entryDate, order: .reverse) private var trades: [PaperTrade]

    @State private var segment: Segment = .holdings
    @State private var selectedTrade: PaperTrade?
    @State private var isImporting = false

    enum Segment: Hashable, CaseIterable {
        case holdings, closed
    }

    init(segment: Segment = .holdings) {
        _segment = State(initialValue: segment)
    }

    private var figures: [TradeFigures] { trades.map { TradeFigures($0) } }

    private var summary: PortfolioSummary {
        PnLEngine.summary(
            availableCash: wallets.first?.availableCash ?? 0,
            initialCapital: wallets.first?.initialCapital ?? 0,
            trades: figures
        )
    }

    private var winRates: [PatternWinRate] { PnLEngine.winRates(figures) }
    private var openTrades: [PaperTrade] { trades.filter(\.isOpen) }
    private var closedTrades: [PaperTrade] { trades.filter { !$0.isOpen } }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                TabStrip(items: Segment.allCases, selection: $segment) { segment in
                    switch segment {
                    case .holdings: "Holdings (\(openTrades.count))"
                    case .closed: "Closed (\(closedTrades.count))"
                    }
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                        if let market, let update = market.update {
                            MarketUpdateBanner(update: update, onDismiss: market.dismissUpdate)
                        }
                        switch segment {
                        case .holdings: holdings
                        case .closed: closed
                        }
                    }
                    .padding(Theme.Spacing.l)
                }
            }
            .background(Theme.canvas)
            .navigationTitle("Portfolio")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isImporting = true
                    } label: {
                        Label("Import Screener CSV", systemImage: "square.and.arrow.down")
                    }
                }
            }
            .screenerImporter(isPresented: $isImporting)
            .sheet(item: $selectedTrade) { trade in
                HoldingSheet(trade: trade)
            }
        }
    }

    // MARK: Holdings

    @ViewBuilder
    private var holdings: some View {
        let summary = summary
        VStack(spacing: Theme.Spacing.m) {
            HStack(alignment: .top) {
                MetricTile(title: "Invested", value: INRFormat.currency(summary.openCost))
                MetricTile(title: "Current", value: INRFormat.currency(summary.marketValue))
            }
            Divider()
            HStack(alignment: .firstTextBaseline) {
                Text("P&L")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(INRFormat.signedCurrency(summary.unrealizedPnL))
                    .font(.headline)
                    .foregroundStyle(Theme.pnlColor(summary.unrealizedPnL))
                Text(INRFormat.signedPercent(summary.unrealizedPercentOfCost))
                    .font(.caption)
                    .foregroundStyle(Theme.pnlColor(summary.unrealizedPnL))
            }
            .monospacedDigit()
            .accessibilityElement(children: .combine)
        }
        .flatCard()
        fundsLine(summary)

        if openTrades.isEmpty {
            ContentUnavailableView {
                Label("No holdings", systemImage: "briefcase")
            } description: {
                Text("Buy from the Watchlist, plan a trade in the Scanner, or import a screener basket.")
            } actions: {
                Button("Import screener CSV") { isImporting = true }
                    .buttonStyle(.outline(fullWidth: false))
            }
        } else {
            tradeList(openTrades, tappable: true)
            if let missing = market?.missingSymbols, !missing.isEmpty {
                Text("No market data for \(missing.joined(separator: ", ")) — update \(missing.count == 1 ? "its" : "their") price by hand.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func fundsLine(_ summary: PortfolioSummary) -> some View {
        HStack(alignment: .top, spacing: Theme.Spacing.l) {
            MetricTile(title: "Available cash", value: INRFormat.currency(summary.availableCash))
            MetricTile(title: "Virtual equity", value: INRFormat.currency(summary.equity),
                       subtitle: "\(INRFormat.signedCurrency(summary.totalPnL)) overall")
        }
        .padding(.horizontal, Theme.Spacing.xs)
    }

    // MARK: Closed

    @ViewBuilder
    private var closed: some View {
        let summary = summary
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            HStack(alignment: .firstTextBaseline) {
                Text("Realized P&L")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(INRFormat.signedCurrency(summary.realizedPnL))
                    .font(.headline)
                    .foregroundStyle(Theme.pnlColor(summary.realizedPnL))
                Text("\(INRFormat.signedPercent(summary.realizedPercentOfCapital)) of capital")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .monospacedDigit()
            .accessibilityElement(children: .combine)
            if !winRates.isEmpty {
                Divider()
                Text("Win rate by pattern")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Theme.Spacing.s) {
                        ForEach(winRates) { rate in
                            Pill(
                                text: "\(rate.patternType) · \(Self.winRateText(rate.rate)) (\(rate.wins)/\(rate.closed))",
                                tint: rate.rate >= 0.5 ? Theme.profit : Theme.loss
                            )
                        }
                    }
                }
            }
        }
        .flatCard()

        if closedTrades.isEmpty {
            ContentUnavailableView(
                "No closed trades yet",
                systemImage: "clock.arrow.circlepath",
                description: Text("Exited trades and their results appear here.")
            )
        } else {
            tradeList(closedTrades, tappable: false)
        }
    }

    // MARK: Pieces

    private func tradeList(_ list: [PaperTrade], tappable: Bool) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(list) { trade in
                Group {
                    if tappable {
                        Button {
                            selectedTrade = trade
                        } label: {
                            HoldingRow(trade: trade)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Shows the holding: exit, add or update the price")
                    } else {
                        HoldingRow(trade: trade)
                    }
                }
                Divider()
            }
        }
    }

    /// 0…1 → `67%`. `INRFormat` only offers a signed percent; this uses the same `en_IN` locale.
    private static func winRateText(_ rate: Double) -> String {
        rate.formatted(.percent.precision(.fractionLength(0)).locale(INRFormat.locale))
    }
}

#Preview("Holdings") {
    PortfolioView()
        .environment(MarketStore.preview)
        .modelContainer(PreviewSampleData.shared)
}

#Preview("Closed") {
    PortfolioView(segment: .closed)
        .environment(MarketStore.preview)
        .modelContainer(PreviewSampleData.shared)
}
