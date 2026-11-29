import SwiftData
import SwiftUI

/// Pick list for a screener CSV (D19). Every stock starts selected except ones already held or without a price.
/// Each is sized at the amount per stock (D18) against the cash left, bought at the latest synced close (or the
/// file's close when the stock isn't in the market data), with no stop-loss or target (D17).
struct ScreenerImportView: View {
    let file: ScreenerFile

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(MarketStore.self) private var market: MarketStore?
    @Query private var wallets: [VirtualWallet]
    @Query private var profiles: [UserRiskProfile]
    @Query private var trades: [PaperTrade]

    @State private var selection: Set<Int> = []
    @State private var patternName: String
    @State private var amountText = ""
    @State private var hasAppliedDefaults = false
    @State private var results: [BuyResult]?
    @State private var purchases = 0
    @FocusState private var isEditing: Bool

    init(file: ScreenerFile) {
        self.file = file
        _patternName = State(initialValue: file.patternName)
    }

    struct BuyResult: Identifiable {
        let id: Int
        let symbol: String
        let detail: String
        let succeeded: Bool
    }

    private struct Quote {
        let price: Double
        let source: String
    }

    // MARK: Derived values

    private var heldSymbols: Set<String> { Set(trades.filter(\.isOpen).map(\.symbol)) }
    private var amount: Double? { DecimalInput.parse(amountText).flatMap { $0 > 0 ? $0 : nil } }
    private var availableCash: Double { wallets.first?.availableCash ?? 0 }

    /// Latest synced close, else the file's close.
    private func quote(for row: ScreenerRow) -> Quote? {
        if let synced = market?.quote(for: row.symbol) {
            return Quote(price: synced.close, source: "Close \(MarketCalendar.text(synced.date))")
        }
        if let close = row.close {
            return Quote(price: close, source: "CSV close")
        }
        return nil
    }

    private var selectedRows: [ScreenerRow] { file.rows.filter { selection.contains($0.id) } }

    private var plan: ScreenerBuyPlan {
        ScreenerBuyPlan(
            items: selectedRows.map { ScreenerBuyPlan.Item(id: $0.id, price: quote(for: $0)?.price) },
            amountPerStock: amount ?? 0,
            availableCash: availableCash
        )
    }

    private var pattern: String {
        let trimmed = patternName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Screener Import" : trimmed
    }

    // MARK: Body

    var body: some View {
        NavigationStack {
            Group {
                if let results {
                    resultsList(results)
                } else {
                    pickList
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.canvas)
            .navigationTitle("Basket")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: results == nil ? .cancellationAction : .confirmationAction) {
                    Button(results == nil ? "Cancel" : "Done") { dismiss() }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { isEditing = false }
                }
            }
            .onAppear(perform: applyDefaults)
            .sensoryFeedback(.success, trigger: purchases)
        }
    }

    private var pickList: some View {
        Form {
            Section {
                LabeledContent("File") {
                    Text(file.fileName)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                HStack(spacing: Theme.Spacing.xs) {
                    Text("Pattern")
                        .frame(minWidth: 96, alignment: .leading)
                    TextField("Pattern name", text: $patternName)
                        .focused($isEditing)
                }
                HStack(spacing: Theme.Spacing.xs) {
                    Text("Per stock")
                        .frame(minWidth: 96, alignment: .leading)
                    Text("₹")
                        .foregroundStyle(.secondary)
                    TextField("Amount", text: $amountText)
                        .keyboardType(.decimalPad)
                        .monospacedDigit()
                        .focused($isEditing)
                }
                LabeledContent("Available cash") {
                    Text(INRFormat.currency(availableCash))
                        .monospacedDigit()
                }
            } header: {
                Text("Paper buy")
            } footer: {
                Text("No stop-loss or target is set. Quantity = amount ÷ price, rounded down, within the cash left.")
            }

            Section {
                ForEach(file.rows) { row in
                    stockRow(row)
                }
            } header: {
                HStack {
                    Text(file.rows.count == 1 ? "1 stock" : "\(file.rows.count) stocks")
                    Spacer()
                    Button("All") { selection = Set(file.rows.filter { quote(for: $0) != nil }.map(\.id)) }
                        .buttonStyle(.borderless)
                    Button("None") { selection = [] }
                        .buttonStyle(.borderless)
                }
            } footer: {
                if file.skippedRows > 0 {
                    Text("\(file.skippedRows) row(s) skipped: no valid NSE symbol, or a repeat.")
                }
            }

            Section {
                summary
            }
        }
        .safeAreaInset(edge: .bottom) { buyButton }
    }

    private func stockRow(_ row: ScreenerRow) -> some View {
        let isSelected = selection.contains(row.id)
        let quote = quote(for: row)
        let line = plan.line(for: row.id)
        return Button {
            if isSelected { selection.remove(row.id) } else { selection.insert(row.id) }
        } label: {
            HStack(alignment: .top, spacing: Theme.Spacing.m) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Theme.profit : Color.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: Theme.Spacing.xs) {
                        if isSelected {
                            Badge(text: "Buy", tint: Theme.buy)
                        }
                        Text(row.symbol)
                            .font(.subheadline.weight(.medium))
                        if heldSymbols.contains(row.symbol) {
                            Text("Already held")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Theme.target)
                        }
                    }
                    if let name = row.name ?? market?.quote(for: row.symbol)?.name {
                        Text(name)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    if !row.details.isEmpty {
                        Text(row.details.joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: Theme.Spacing.s)
                VStack(alignment: .trailing, spacing: 2) {
                    if let quote {
                        Text(INRFormat.currency(quote.price))
                            .font(.subheadline)
                            .monospacedDigit()
                        Text(quote.source)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("No price")
                            .font(.subheadline)
                            .foregroundStyle(Theme.loss)
                    }
                    if isSelected, let line {
                        Text(line.quantity > 0
                             ? "\(INRFormat.quantity(line.quantity)) \(line.quantity == 1 ? "share" : "shares")"
                                + " · \(INRFormat.currency(line.cost))"
                             : (line.price == nil ? "Can't buy" : "Not enough cash"))
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(line.quantity > 0 ? Theme.profit : Theme.loss)
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var summary: some View {
        let plan = plan
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            summaryRow("Stocks to buy", "\(plan.buyableCount) of \(selection.count) selected")
            summaryRow("Total cost", INRFormat.currency(plan.totalCost))
            summaryRow("Cash after", INRFormat.currency(plan.cashAfter))
            if plan.buyableCount < selection.count {
                Label("Some selected stocks can't be bought — no price, or not enough cash left.",
                      systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(Theme.loss)
            }
        }
    }

    private var buyButton: some View {
        let plan = plan
        let count = plan.buyableCount
        return VStack(spacing: Theme.Spacing.m) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Required")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(INRFormat.currency(plan.totalCost))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Available")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(INRFormat.currency(availableCash))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                }
            }
            SwipeToConfirm(
                title: count == 0 ? "Select stocks to buy" : "Swipe to buy \(count) stock\(count == 1 ? "" : "s")",
                tint: Theme.buy,
                isEnabled: count > 0,
                action: buySelected
            )
        }
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.vertical, Theme.Spacing.m)
        .background(Theme.canvas)
        .overlay(alignment: .top) { Divider() }
    }

    private func resultsList(_ results: [BuyResult]) -> some View {
        List {
            Section {
                ForEach(results) { result in
                    HStack(alignment: .top, spacing: Theme.Spacing.m) {
                        Image(systemName: result.succeeded ? "checkmark.circle.fill" : "xmark.circle")
                            .foregroundStyle(result.succeeded ? Theme.profit : Theme.loss)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(result.symbol)
                                .font(.headline)
                            Text(result.detail)
                                .font(.subheadline)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: {
                let bought = results.filter(\.succeeded).count
                Text("Bought \(bought) of \(results.count)")
            } footer: {
                Text("New positions are in the Portfolio tab. Their prices update from each daily sync.")
            }
        }
    }

    private func summaryRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .monospacedDigit()
        }
        .font(.subheadline)
    }

    // MARK: Actions

    /// Once, when the sheet appears: amount from the profile; select every row that has a price and isn't held.
    private func applyDefaults() {
        guard !hasAppliedDefaults else { return }
        hasAppliedDefaults = true
        amountText = DecimalInput.text(profiles.first?.resolvedAmountPerTrade ?? DataSeeder.defaultAmountPerTrade)
        selection = Set(file.rows.filter { quote(for: $0) != nil && !heldSymbols.contains($0.symbol) }.map(\.id))
    }

    /// Opens one trade per buyable line, in order. Each `open` commits on its own, so a failure leaves earlier buys
    /// in place and is reported on its row.
    private func buySelected() {
        isEditing = false
        let plan = plan // fixed before buying: cash changes with every trade
        let ledger = TradeLedger(context: modelContext)
        var outcomes: [BuyResult] = []
        for row in selectedRows {
            guard let line = plan.line(for: row.id), let price = line.price, line.quantity > 0 else {
                let reason = plan.line(for: row.id)?.price == nil ? "Skipped: no price" : "Skipped: not enough cash"
                outcomes.append(BuyResult(id: row.id, symbol: row.symbol, detail: reason, succeeded: false))
                continue
            }
            do {
                try ledger.open(TradeDraft(
                    symbol: row.symbol,
                    patternType: pattern,
                    entryPrice: price,
                    quantity: line.quantity,
                    notes: ScreenerCSV.notes(for: row, fileName: file.fileName)
                ))
                outcomes.append(BuyResult(
                    id: row.id, symbol: row.symbol,
                    detail: "\(INRFormat.quantity(line.quantity)) × \(INRFormat.currency(price)) = \(INRFormat.currency(line.cost))",
                    succeeded: true
                ))
            } catch {
                outcomes.append(BuyResult(id: row.id, symbol: row.symbol, detail: error.localizedDescription, succeeded: false))
            }
        }
        if outcomes.contains(where: \.succeeded) { purchases += 1 }
        results = outcomes
    }
}

#Preview {
    ScreenerImportView(file: ScreenerFile(
        fileName: "29-11-2026-channelascending.csv",
        patternName: "Channel Ascending",
        rows: [
            ScreenerRow(id: 0, symbol: "NAM-INDIA", name: "Nippon Life India Asset Management Ltd", close: 1_047,
                        lowerLine: 1_038.5, upperLine: 1_206.8, details: ["Near lower line", "RSI 50.26"]),
            ScreenerRow(id: 1, symbol: "SUZLON", name: nil, close: 53, lowerLine: nil, upperLine: nil, details: []),
            ScreenerRow(id: 2, symbol: "NEWCO", name: "Not in the market data", close: nil, lowerLine: nil,
                        upperLine: nil, details: []),
        ],
        skippedRows: 1
    ))
    .environment(MarketStore.preview)
    .modelContainer(PreviewSampleData.shared)
}
