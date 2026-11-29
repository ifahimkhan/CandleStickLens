import SwiftData
import SwiftUI

/// Virtual equity, cash and P&L at a glance, the latest market-sync news, pattern win rates, and the open / closed
/// trade lists. Screener CSVs can be imported from the toolbar (D19).
struct PortfolioDashboardView: View {
    @Environment(MarketStore.self) private var market: MarketStore?
    @Query private var wallets: [VirtualWallet]
    @Query(sort: \PaperTrade.entryDate, order: .reverse) private var trades: [PaperTrade]

    @State private var segment: Segment = .open
    @State private var selectedTrade: PaperTrade?
    @State private var isImporting = false

    enum Segment: String, CaseIterable, Identifiable {
        case open = "Open Positions"
        case closed = "Closed History"

        var id: Self { self }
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

    private var visibleTrades: [PaperTrade] {
        trades.filter { segment == .open ? $0.isOpen : !$0.isOpen }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    if let market, let update = market.update {
                        MarketUpdateBanner(update: update, onDismiss: market.dismissUpdate)
                    }
                    metricsGrid
                    if !winRates.isEmpty { winRatePills }
                    Picker("Trades", selection: $segment) {
                        ForEach(Segment.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    tradeList
                    if segment == .open, let missing = market?.missingSymbols, !missing.isEmpty {
                        Text("No market data for \(missing.joined(separator: ", ")) — update \(missing.count == 1 ? "its" : "their") price by hand.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(Theme.Spacing.l)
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
                UpdatePriceSheet(trade: trade)
            }
        }
    }

    private var metricsGrid: some View {
        let summary = summary
        return LazyVGrid(
            columns: [GridItem(.flexible(), spacing: Theme.Spacing.m), GridItem(.flexible(), spacing: Theme.Spacing.m)],
            spacing: Theme.Spacing.m
        ) {
            MetricTile(
                title: "Virtual Equity",
                value: INRFormat.currency(summary.equity),
                subtitle: "\(INRFormat.signedCurrency(summary.totalPnL)) overall"
            )
            MetricTile(
                title: "Available Cash",
                value: INRFormat.currency(summary.availableCash),
                subtitle: "\(summary.openCount) open"
            )
            MetricTile(
                title: "Realized P&L",
                value: INRFormat.signedCurrency(summary.realizedPnL),
                subtitle: "\(INRFormat.signedPercent(summary.realizedPercentOfCapital)) of capital",
                tone: Theme.pnlColor(summary.realizedPnL)
            )
            MetricTile(
                title: "Unrealized P&L",
                value: INRFormat.signedCurrency(summary.unrealizedPnL),
                subtitle: "\(INRFormat.signedPercent(summary.unrealizedPercentOfCost)) of cost",
                tone: Theme.pnlColor(summary.unrealizedPnL)
            )
        }
    }

    private var winRatePills: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text("Win rate by pattern")
                .font(.subheadline.weight(.semibold))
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

    @ViewBuilder
    private var tradeList: some View {
        if visibleTrades.isEmpty {
            switch segment {
            case .open:
                ContentUnavailableView(
                    "No open positions",
                    systemImage: "tray",
                    description: Text("Scan a chart in the Scanner tab, buy from the Market tab, or import a screener CSV.")
                )
            case .closed:
                ContentUnavailableView(
                    "No closed trades yet",
                    systemImage: "clock.arrow.circlepath",
                    description: Text("Closed trades and their results appear here.")
                )
            }
        } else {
            LazyVStack(spacing: Theme.Spacing.m) {
                ForEach(visibleTrades) { trade in
                    if trade.isOpen {
                        Button {
                            selectedTrade = trade
                        } label: {
                            TradeRowView(trade: trade)
                                .flatCard()
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Update the price or close the trade")
                    } else {
                        TradeRowView(trade: trade)
                            .flatCard()
                    }
                }
            }
        }
    }

    /// 0…1 → `67%`. `INRFormat` only offers a signed percent; this uses the same `en_IN` locale.
    private static func winRateText(_ rate: Double) -> String {
        rate.formatted(.percent.precision(.fractionLength(0)).locale(INRFormat.locale))
    }
}

#Preview {
    PortfolioDashboardView()
        .environment(MarketStore.preview)
        .modelContainer(PreviewSampleData.shared)
}
