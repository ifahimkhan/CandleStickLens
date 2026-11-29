import Foundation

/// Sizes a screener "Buy selected" (D18, D19): each stock gets `amountPerStock` at its price, in list order, capped
/// by the cash left after the stocks before it — exactly what `TradeLedger.open` will deduct, one trade at a time.
nonisolated struct ScreenerBuyPlan: Sendable, Equatable {
    nonisolated struct Item: Sendable, Equatable {
        var id: Int
        /// Buy price; `nil` when neither the market data nor the file has one.
        var price: Double?
    }

    nonisolated struct Line: Sendable, Equatable, Identifiable {
        var id: Int
        var price: Double?
        /// 0 when the price is missing or the remaining cash can't buy one share.
        var quantity: Int
        var cost: Double
    }

    var lines: [Line]
    var totalCost: Double
    var cashAfter: Double

    init(items: [Item], amountPerStock: Double, availableCash: Double) {
        var cash = Money.roundToPaise(availableCash)
        var lines: [Line] = []
        for item in items {
            guard let price = item.price.map(Money.roundToPaise), price > 0 else {
                lines.append(Line(id: item.id, price: nil, quantity: 0, cost: 0))
                continue
            }
            let quantity = PositionSizer.quantity(forAmount: amountPerStock, price: price, availableCash: cash)
            let cost = PositionSizer.capitalRequired(quantity: quantity, price: price)
            cash = Money.roundToPaise(cash - cost)
            lines.append(Line(id: item.id, price: price, quantity: quantity, cost: cost))
        }
        self.lines = lines
        self.totalCost = Money.roundToPaise(lines.reduce(0) { $0 + $1.cost })
        self.cashAfter = cash
    }

    var buyableCount: Int { lines.filter { $0.quantity > 0 }.count }

    func line(for id: Int) -> Line? { lines.first { $0.id == id } }
}
