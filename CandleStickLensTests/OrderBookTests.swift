import Foundation
import Testing
@testable import CandleStickLens

@Suite("OrderBook")
struct OrderBookTests {
    private static func day(_ n: Double) -> Date { Date(timeIntervalSince1970: 1_800_000_000 + n * 86_400) }

    @Test("An open trade is one BUY; a closed trade adds a SELL at its exit; newest first")
    func orders() {
        let orders = OrderBook.orders(from: [
            .init(id: UUID(), symbol: "NAM-INDIA", patternType: "Channel Ascending", quantity: 9,
                  entryPrice: 1_047, entryDate: Self.day(5)),
            .init(id: UUID(), symbol: "IRFC", patternType: "Bullish Hammer", quantity: 400,
                  entryPrice: 140, entryDate: Self.day(1), exitPrice: 143.75, exitDate: Self.day(3)),
        ])
        #expect(orders.map(\.side) == [.buy, .sell, .buy])
        #expect(orders.map(\.symbol) == ["NAM-INDIA", "IRFC", "IRFC"])
        #expect(orders[1].price == 143.75 && orders[1].quantity == 400 && orders[1].date == Self.day(3))
        #expect(orders[2].price == 140 && orders[2].date == Self.day(1))
        #expect(Set(orders.map(\.id)).count == 3, "one id per order")
    }

    @Test("A trade closed at the same instant it opened lists its SELL first")
    func sameInstant() {
        let orders = OrderBook.orders(from: [
            .init(id: UUID(), symbol: "NHPC", patternType: "Custom Setup", quantity: 1, entryPrice: 85,
                  entryDate: Self.day(2), exitPrice: 84, exitDate: Self.day(2)),
        ])
        #expect(orders.map(\.side) == [.sell, .buy])
    }

    @Test("No trades, no orders")
    func empty() {
        #expect(OrderBook.orders(from: []).isEmpty)
    }
}
