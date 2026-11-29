import SwiftData
import SwiftUI

/// Orders tab (D21): **Executed** lists every paper order — one BUY per trade at its entry and one SELL per exit,
/// newest first — derived by `OrderBook`, never stored. **Baskets** buys a screener CSV's stocks together (D19).
struct OrdersView: View {
    @Query private var trades: [PaperTrade]
    @Query private var profiles: [UserRiskProfile]

    @State private var segment: Segment = .executed
    @State private var selectedTrade: PaperTrade?
    @State private var isImporting = false

    enum Segment: Hashable, CaseIterable {
        case executed, baskets
    }

    init(segment: Segment = .executed) {
        _segment = State(initialValue: segment)
    }

    private var orders: [PaperOrder] {
        OrderBook.orders(from: trades.map { OrderBook.TradeRecord($0) })
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                TabStrip(items: Segment.allCases, selection: $segment) { segment in
                    switch segment {
                    case .executed: "Executed (\(orders.count))"
                    case .baskets: "Baskets"
                    }
                }
                switch segment {
                case .executed: executed
                case .baskets: baskets
                }
            }
            .background(Theme.canvas)
            .navigationTitle("Orders")
            .navigationBarTitleDisplayMode(.inline)
            .screenerImporter(isPresented: $isImporting)
            .sheet(item: $selectedTrade) { trade in
                HoldingSheet(trade: trade)
            }
        }
    }

    @ViewBuilder
    private var executed: some View {
        if orders.isEmpty {
            ContentUnavailableView(
                "No orders yet",
                systemImage: "doc.text",
                description: Text("Paper buys and exits appear here, newest first.")
            )
        } else {
            List {
                ForEach(orders) { order in
                    orderRow(order)
                        .listRowInsets(EdgeInsets(top: 0, leading: Theme.Spacing.l, bottom: 0, trailing: Theme.Spacing.l))
                        .listRowBackground(Theme.canvas)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    /// Orders of open positions open the holding; the rest are plain rows (not greyed-out buttons).
    @ViewBuilder
    private func orderRow(_ order: PaperOrder) -> some View {
        if let trade = trades.first(where: { $0.id == order.tradeID }), trade.isOpen {
            Button {
                selectedTrade = trade
            } label: {
                OrderRow(order: order)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows the holding")
        } else {
            OrderRow(order: order)
        }
    }

    private var baskets: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                Label("Screener basket", systemImage: "tray.full")
                    .font(.headline)
                Text("Import a screener CSV to buy its stocks together. Every stock is selected except ones you already hold; each gets \(INRFormat.currency(profiles.first?.resolvedAmountPerTrade ?? DataSeeder.defaultAmountPerTrade)) at the latest synced close, with no stop-loss or target. Change the amount in Account.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("The file needs a Ticker column; Close, Lower line and Upper line are used when present.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button {
                    isImporting = true
                } label: {
                    Label("Import screener CSV", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(.filled(Theme.accent))
                .padding(.top, Theme.Spacing.s)
            }
            .flatCard()
            .padding(Theme.Spacing.l)
        }
    }
}

/// One executed order, broker style:
///
///     BUY  9 / 9                    27 Nov, 15:21
///     NAM-INDIA                          1,047.00
///     NSE · CNC · Channel Ascending      COMPLETE
struct OrderRow: View {
    let order: PaperOrder

    private var sideTint: Color { order.side == .buy ? Theme.buy : Theme.sell }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Badge(text: order.side.rawValue, tint: sideTint)
                Text("\(INRFormat.quantity(order.quantity)) / \(INRFormat.quantity(order.quantity))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(order.date, format: .dateTime.day().month(.abbreviated).hour().minute())
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(alignment: .firstTextBaseline) {
                Text(order.symbol)
                    .font(.subheadline)
                Spacer()
                Text(INRFormat.currency(order.price))
                    .font(.subheadline)
            }
            HStack {
                Text("NSE · CNC · \(order.patternType)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                Badge(text: "Complete", tint: Theme.profit)
            }
        }
        .monospacedDigit()
        .padding(.vertical, Theme.Spacing.m)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    OrdersView()
        .environment(MarketStore.preview)
        .modelContainer(PreviewSampleData.shared)
}
