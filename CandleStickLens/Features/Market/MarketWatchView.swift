import SwiftData
import SwiftUI

/// Market tab: every stock in the synced daily data with its latest close and day change, searchable and sortable,
/// with the sync status on top and the screener CSV import in the toolbar.
struct MarketWatchView: View {
    @Environment(MarketStore.self) private var market: MarketStore?
    @Environment(\.modelContext) private var modelContext
    @Query private var trades: [PaperTrade]

    @State private var searchText = ""
    @State private var order: Order = .symbol
    @State private var isImporting = false

    enum Order: String, CaseIterable, Identifiable {
        case symbol = "Symbol"
        case gainers = "Top gainers"
        case losers = "Top losers"

        var id: Self { self }
    }

    private var heldSymbols: Set<String> { Set(trades.filter(\.isOpen).map(\.symbol)) }

    private var visibleQuotes: [MarketQuote] {
        let quotes = market?.dataset?.quotes ?? []
        let query = searchText.trimmingCharacters(in: .whitespaces)
        let matches = query.isEmpty ? quotes : quotes.filter {
            $0.symbol.localizedCaseInsensitiveContains(query) || ($0.name?.localizedCaseInsensitiveContains(query) ?? false)
        }
        switch order {
        case .symbol:
            return matches
        case .gainers:
            return matches.sorted { ($0.changePercent ?? -.infinity) > ($1.changePercent ?? -.infinity) }
        case .losers:
            return matches.sorted { ($0.changePercent ?? .infinity) < ($1.changePercent ?? .infinity) }
        }
    }

    var body: some View {
        NavigationStack {
            content
                .background(Theme.canvas)
                .navigationTitle("Market")
                .navigationDestination(for: String.self) { symbol in
                    StockDetailView(symbol: symbol)
                }
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            isImporting = true
                        } label: {
                            Label("Import Screener CSV", systemImage: "square.and.arrow.down")
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Picker("Sort", selection: $order) {
                                ForEach(Order.allCases) { Text($0.rawValue).tag($0) }
                            }
                        } label: {
                            Label("Sort", systemImage: "arrow.up.arrow.down")
                        }
                    }
                }
                .screenerImporter(isPresented: $isImporting)
        }
    }

    @ViewBuilder
    private var content: some View {
        if let market, market.dataset != nil {
            List {
                Section {
                    MarketStatusCard(market: market)
                        .listRowInsets(EdgeInsets(top: Theme.Spacing.s, leading: Theme.Spacing.l,
                                                  bottom: Theme.Spacing.s, trailing: Theme.Spacing.l))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                Section {
                    ForEach(visibleQuotes) { quote in
                        NavigationLink(value: quote.symbol) {
                            MarketQuoteRow(quote: quote, isHeld: heldSymbols.contains(quote.symbol))
                        }
                        .listRowBackground(Theme.surface)
                    }
                } header: {
                    Text("\(INRFormat.quantity(visibleQuotes.count)) stocks · \(order.rawValue)")
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .searchable(text: $searchText, prompt: "Symbol or company")
            .refreshable { await market.sync(context: modelContext) }
            .overlay {
                if visibleQuotes.isEmpty, !searchText.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                }
            }
        } else if let market, market.isBusy {
            ProgressView(market.phase == .loading ? "Loading saved prices…" : "Downloading daily prices (about 7 MB)…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ContentUnavailableView {
                Label("No market data yet", systemImage: "chart.bar.xaxis")
            } description: {
                Text(market?.errorMessage
                     ?? "Sync daily closes for about 800 NSE stocks from your stock-entry repository on GitHub.")
            } actions: {
                if let market, market.canSync {
                    Button("Sync Now") { Task { await market.sync(context: modelContext) } }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.target)
                }
            }
        }
    }
}

/// Data date, last check, Sync button and any sync problem.
struct MarketStatusCard: View {
    let market: MarketStore
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(market.dataset?.latestDate.map { "Daily closes · \(MarketCalendar.text($0, withYear: true))" }
                         ?? "No market data")
                        .font(.headline)
                    Group {
                        if let lastCheckedAt = market.lastCheckedAt {
                            Text("Checked \(lastCheckedAt, format: .relative(presentation: .named))")
                        } else {
                            Text(market.canSync ? "Not synced yet" : "Sample data")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                if market.phase == .syncing {
                    ProgressView()
                        .accessibilityLabel("Syncing")
                } else if market.canSync {
                    Button("Sync Now") { Task { await market.sync(context: modelContext) } }
                        .buttonStyle(.bordered)
                        .tint(Theme.target)
                        .disabled(market.isBusy)
                }
            }
            if let errorMessage = market.errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(Theme.loss)
            }
            if let notice = market.notice {
                Text(notice)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .flatCard(padding: Theme.Spacing.m)
    }
}

/// One stock in the watch list.
struct MarketQuoteRow: View {
    let quote: MarketQuote
    var isHeld = false

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Theme.Spacing.xs) {
                    Text(quote.symbol)
                        .font(.headline)
                    if isHeld {
                        Text("Held")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Theme.target)
                            .padding(.horizontal, Theme.Spacing.xs)
                            .overlay(Capsule().strokeBorder(Theme.target, lineWidth: Theme.borderWidth))
                    }
                }
                if let name = quote.name {
                    Text(name)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: Theme.Spacing.s)
            VStack(alignment: .trailing, spacing: 2) {
                Text(INRFormat.currency(quote.close))
                    .font(.subheadline)
                    .monospacedDigit()
                if let change = quote.changePercent {
                    Text(INRFormat.signedPercent(change))
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.pnlColor(change))
                }
            }
        }
        .frame(minHeight: Theme.minTouch)
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    MarketWatchView()
        .environment(MarketStore.preview)
        .modelContainer(PreviewSampleData.shared)
}
