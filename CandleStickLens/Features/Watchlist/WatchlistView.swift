import SwiftData
import SwiftUI

/// Watchlist tab (D21): five numbered watchlists of synced stocks, broker style (D20).
///
/// **Search & add** searches every synced stock — all of them while the box is empty — and toggles it in the current
/// list. Rows show the latest daily close coloured by the day's change; tapping one opens its instrument sheet. Pull
/// to refresh syncs prices (D16); swipe to delete; **Edit** reorders when sorted by "My order".
struct WatchlistView: View {
    @Environment(MarketStore.self) private var market: MarketStore?
    @Environment(\.modelContext) private var modelContext
    @Query(sort: [SortDescriptor(\WatchlistItem.position), SortDescriptor(\WatchlistItem.addedAt)])
    private var items: [WatchlistItem]
    @Query private var trades: [PaperTrade]

    @State private var list = 1
    @State private var query = ""
    @State private var order: Order = .manual
    @State private var selected: SelectedStock?
    @State private var errorMessage: String?
    @FocusState private var isSearching: Bool

    enum Order: String, CaseIterable, Identifiable {
        case manual = "My order"
        case symbol = "Symbol"
        case gainers = "Top gainers"
        case losers = "Top losers"

        var id: Self { self }
    }

    struct SelectedStock: Identifiable {
        let symbol: String
        var id: String { symbol }
    }

    // MARK: Derived values

    private var isSearchMode: Bool { isSearching || !query.isEmpty }
    private var listItems: [WatchlistItem] { items.filter { $0.listNumber == list } }
    private var listSymbols: Set<String> { Set(listItems.map(\.symbol)) }

    /// Shares held per symbol, across open trades.
    private var heldQuantity: [String: Int] {
        trades.filter(\.isOpen).reduce(into: [:]) { $0[$1.symbol, default: 0] += $1.quantity }
    }

    private var rows: [WatchlistRowModel] {
        let models = listItems.map { WatchlistRowModel(symbol: $0.symbol, quote: market?.quote(for: $0.symbol)) }
        switch order {
        case .manual:
            return models
        case .symbol:
            return models.sorted { $0.symbol < $1.symbol }
        case .gainers:
            return models.sorted { ($0.quote?.changePercent ?? -.infinity) > ($1.quote?.changePercent ?? -.infinity) }
        case .losers:
            return models.sorted { ($0.quote?.changePercent ?? .infinity) < ($1.quote?.changePercent ?? .infinity) }
        }
    }

    private var searchResults: [MarketQuote] {
        let quotes = market?.dataset?.quotes ?? []
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return quotes }
        return quotes.filter {
            $0.symbol.localizedCaseInsensitiveContains(text) || ($0.name?.localizedCaseInsensitiveContains(text) ?? false)
        }
    }

    /// Held symbols not yet in the current list.
    private var holdingsToAdd: [String] {
        heldQuantity.keys.filter { !listSymbols.contains($0) }.sorted()
    }

    private var hasErrorMessage: Binding<Bool> {
        Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
    }

    // MARK: Body

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                TabStrip(items: Array(WatchlistBook.lists), selection: $list) { "Watchlist \($0)" }
                HStack(spacing: Theme.Spacing.s) {
                    SearchField(prompt: "Search & add", text: $query,
                                trailing: "\(listItems.count) / \(WatchlistBook.capacity)", focus: $isSearching)
                    if isSearchMode {
                        Button("Cancel") {
                            query = ""
                            isSearching = false
                        }
                        .font(.subheadline)
                        .frame(minHeight: Theme.minTouch)
                    }
                }
                .padding(.horizontal, Theme.Spacing.l)
                .padding(.vertical, Theme.Spacing.s)
                if isSearchMode {
                    searchList
                } else {
                    statusLine
                    watchlist
                }
            }
            .background(Theme.canvas)
            .navigationTitle("Watchlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if order == .manual, !listItems.isEmpty, !isSearchMode { EditButton() }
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
            .sheet(item: $selected) { stock in
                InstrumentSheet(symbol: stock.symbol, list: list)
            }
            .alert("Watchlist", isPresented: hasErrorMessage) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    // MARK: Sections

    /// "Close 27 Nov 2026 · checked 5 minutes ago", a spinner while syncing, or the last sync problem.
    @ViewBuilder
    private var statusLine: some View {
        if let market {
            HStack(spacing: Theme.Spacing.s) {
                if market.phase == .syncing || market.phase == .loading {
                    ProgressView()
                        .controlSize(.mini)
                    Text(market.phase == .loading ? "Loading saved prices…" : "Syncing daily prices…")
                } else if let errorMessage = market.errorMessage {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(Theme.loss)
                    Text("\(errorMessage) Pull down to retry.")
                        .foregroundStyle(Theme.loss)
                        .lineLimit(2)
                } else if let latest = market.dataset?.latestDate {
                    Text("Close \(MarketCalendar.text(latest, withYear: true))")
                    if let lastCheckedAt = market.lastCheckedAt {
                        Text("·")
                        Text("checked \(lastCheckedAt, format: .relative(presentation: .named))")
                    }
                } else {
                    Text(market.canSync ? "No prices yet — pull down to sync." : "Sample prices")
                }
                Spacer()
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.bottom, Theme.Spacing.xs)
        }
    }

    @ViewBuilder
    private var watchlist: some View {
        if listItems.isEmpty {
            emptyWatchlist
        } else {
            watchlistRows
        }
    }

    /// Reordering only makes sense in "My order".
    private var moveAction: ((IndexSet, Int) -> Void)? {
        guard order == .manual else { return nil }
        return { source, destination in move(source, destination) }
    }

    private var emptyWatchlist: some View {
        ScrollView {
            ContentUnavailableView {
                Label("Watchlist \(list) is empty", systemImage: "bookmark")
            } description: {
                Text("Search & add from \(INRFormat.quantity(market?.dataset?.quotes.count ?? 0)) synced NSE stocks.")
            } actions: {
                Button("Search & add") { isSearching = true }
                    .buttonStyle(.filled(Theme.accent))
                    .frame(maxWidth: 240)
                if !holdingsToAdd.isEmpty {
                    Button("Add my holdings (\(holdingsToAdd.count))", action: addHoldings)
                        .buttonStyle(.outline(fullWidth: false))
                }
            }
            .padding(.top, Theme.Spacing.xl)
        }
        .refreshable { await sync() }
    }

    private var watchlistRows: some View {
        List {
            ForEach(rows) { row in
                Button {
                    selected = SelectedStock(symbol: row.symbol)
                } label: {
                    WatchlistRow(model: row, heldQuantity: heldQuantity[row.symbol])
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets(top: 0, leading: Theme.Spacing.l, bottom: 0, trailing: Theme.Spacing.l))
                .listRowBackground(Theme.canvas)
            }
            .onDelete(perform: delete)
            .onMove(perform: moveAction)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .refreshable { await sync() }
    }

    @ViewBuilder
    private var searchList: some View {
        if market?.dataset == nil {
            ContentUnavailableView {
                Label("No market data yet", systemImage: "chart.bar.xaxis")
            } description: {
                Text(market?.errorMessage ?? "Sync daily closes for about 800 NSE stocks from your stock-entry repository.")
            } actions: {
                if let market, market.canSync {
                    Button("Sync now") { Task { await sync() } }
                        .buttonStyle(.filled(Theme.accent))
                        .frame(maxWidth: 200)
                        .disabled(market.isBusy)
                }
            }
        } else if searchResults.isEmpty {
            ContentUnavailableView.search(text: query)
        } else {
            List {
                Section {
                    ForEach(searchResults) { quote in
                        searchRow(quote)
                            .listRowInsets(EdgeInsets(top: 0, leading: Theme.Spacing.l, bottom: 0, trailing: Theme.Spacing.s))
                            .listRowBackground(Theme.canvas)
                    }
                } header: {
                    Text("\(INRFormat.quantity(searchResults.count)) stocks · adding to Watchlist \(list)")
                        .font(.caption)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.immediately)
        }
    }

    private func searchRow(_ quote: MarketQuote) -> some View {
        let isInList = listSymbols.contains(quote.symbol)
        return HStack(spacing: Theme.Spacing.s) {
            Button {
                selected = SelectedStock(symbol: quote.symbol)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: Theme.Spacing.xs) {
                        Text(quote.symbol)
                            .font(.subheadline)
                        Badge(text: "NSE")
                    }
                    if let name = quote.name {
                        Text(name)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Text(INRFormat.currency(quote.close))
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(Theme.pnlColor(quote.changePercent ?? 0))
            Button {
                toggle(quote.symbol, isInList: isInList)
            } label: {
                Image(systemName: isInList ? "checkmark.circle.fill" : "plus.circle")
                    .font(.title3)
                    .foregroundStyle(isInList ? Theme.profit : Theme.accent)
                    .frame(minWidth: Theme.minTouch, minHeight: Theme.minTouch)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isInList ? "Remove \(quote.symbol) from Watchlist \(list)" : "Add \(quote.symbol) to Watchlist \(list)")
        }
    }

    // MARK: Actions

    private func sync() async {
        await market?.sync(context: modelContext)
    }

    private func toggle(_ symbol: String, isInList: Bool) {
        let book = WatchlistBook(context: modelContext)
        do {
            if isInList {
                try book.remove(symbol, from: list)
            } else {
                try book.add(symbol, to: list)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func addHoldings() {
        let book = WatchlistBook(context: modelContext)
        do {
            for symbol in holdingsToAdd {
                try book.add(symbol, to: list)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func delete(_ offsets: IndexSet) {
        let symbols = offsets.map { rows[$0].symbol }
        let book = WatchlistBook(context: modelContext)
        do {
            for symbol in symbols {
                try book.remove(symbol, from: list)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func move(_ source: IndexSet, _ destination: Int) {
        do {
            try WatchlistBook(context: modelContext).move(in: list, fromOffsets: source, toOffset: destination)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// A watchlist row's data: the symbol and its latest quote, if the market data has one.
struct WatchlistRowModel: Identifiable {
    let symbol: String
    let quote: MarketQuote?
    var id: String { symbol }
}

/// One watchlist row, broker style:
///
///     NAM-INDIA                       1,047.00
///     NSE  💼 9                 -3.00 (-0.29%)
struct WatchlistRow: View {
    let model: WatchlistRowModel
    var heldQuantity: Int?

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Spacing.m) {
            VStack(alignment: .leading, spacing: 3) {
                Text(model.symbol)
                    .font(.subheadline)
                HStack(spacing: Theme.Spacing.xs) {
                    Text("NSE")
                    if let heldQuantity {
                        Image(systemName: "briefcase.fill")
                            .accessibilityLabel("Held")
                        Text(INRFormat.quantity(heldQuantity))
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: Theme.Spacing.s)
            VStack(alignment: .trailing, spacing: 3) {
                if let quote = model.quote {
                    Text(INRFormat.currency(quote.close))
                        .font(.subheadline)
                        .foregroundStyle(Theme.pnlColor(quote.change ?? 0))
                    if let change = quote.change, let percent = quote.changePercent {
                        Text("\(INRFormat.signedCurrency(change)) (\(INRFormat.signedPercent(percent)))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("—")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("No data")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .monospacedDigit()
        .frame(minHeight: 56)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    WatchlistView()
        .environment(MarketStore.preview)
        .modelContainer(PreviewSampleData.shared)
}
