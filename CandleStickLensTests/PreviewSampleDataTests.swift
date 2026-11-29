import Foundation
import SwiftData
import Testing
@testable import CandleStickLens

/// The preview fixture otherwise only runs when someone opens a preview. Read-only: never mutate the shared container.
@MainActor
@Suite("PreviewSampleData")
struct PreviewSampleDataTests {
    @Test("The shared preview container holds a consistent sample portfolio")
    func samplePortfolio() throws {
        let context = PreviewSampleData.shared.mainContext
        let trades = try context.fetch(FetchDescriptor<PaperTrade>())
        #expect(trades.count == 5)
        #expect(trades.filter(\.isOpen).count == 2)
        #expect(try context.fetchCount(FetchDescriptor<PriceSnapshot>()) == 15)

        let wallet = try #require(try context.fetch(FetchDescriptor<VirtualWallet>()).first)
        #expect(Money.isApproximatelyEqual(wallet.availableCash, 8_972.45))
        let summary = PnLEngine.summary(
            availableCash: wallet.availableCash,
            initialCapital: wallet.initialCapital,
            trades: trades.map { TradeFigures($0) }
        )
        #expect(Money.isApproximatelyEqual(summary.equity, 103_521.45))
        #expect(PreviewSampleData.sampleOpenTrade.symbol == "SUZLON")
    }
}
