import Foundation
import SwiftData

/// Sample data for SwiftUI previews: ONE long-lived in-memory container shared by every `#Preview`.
///
/// Inject it with `.modelContainer(PreviewSampleData.shared)`. A fresh container per preview would be released
/// while its models are still on screen and crash the preview. Compiled in all configurations on purpose,
/// because `#Preview` blocks compile in Release too.
///
/// Contents: wallet + risk profile from `DataSeeder`, 2 open and 3 closed trades. Cash satisfies
/// CLAUDE.md → Domain Math: ₹1,00,000 − ₹93,527.55 open cost + ₹2,500 realized = ₹8,972.45
/// (equity ₹1,03,521.45 at the sample LTPs).
enum PreviewSampleData {
    static let shared: ModelContainer = makeContainer()

    /// The oldest open trade (SUZLON) from `shared`, so sheet previews and their ledger writes use one container.
    static var sampleOpenTrade: PaperTrade {
        let open = TradeStatus.open.rawValue
        var descriptor = FetchDescriptor<PaperTrade>(
            predicate: #Predicate { $0.statusRaw == open },
            sortBy: [SortDescriptor(\.entryDate)]
        )
        descriptor.fetchLimit = 1
        do {
            guard let trade = try shared.mainContext.fetch(descriptor).first else {
                fatalError("PreviewSampleData has no open trade")
            }
            return trade
        } catch {
            fatalError("PreviewSampleData fetch failed: \(error)")
        }
    }

    private struct Sample {
        let symbol: String
        /// Must match a `PatternTag` raw value exactly.
        let pattern: String
        let entry: Double
        let stopLoss: Double
        let target: Double
        let quantity: Int
        let daysAgo: Double
        /// Prices recorded after entry; the last is the LTP (open) or the exit price (closed).
        let prices: [Double]
        let isClosed: Bool
    }

    private static let samples: [Sample] = [
        Sample(symbol: "SUZLON", pattern: "Bullish Hammer", entry: 52.35, stopLoss: 51.15, target: 54.75,
               quantity: 833, daysAgo: 3, prices: [52.80, 53.00], isClosed: false),
        Sample(symbol: "BHARATBIJ", pattern: "Channel Breakout", entry: 3_120, stopLoss: 3_060, target: 3_240,
               quantity: 16, daysAgo: 2, prices: [3_095, 3_150], isClosed: false),
        Sample(symbol: "BERGEPAINT", pattern: "Morning Star", entry: 480, stopLoss: 470, target: 500,
               quantity: 100, daysAgo: 20, prices: [492.50, 500], isClosed: true),
        Sample(symbol: "IRFC", pattern: "Bullish Hammer", entry: 140, stopLoss: 137.50, target: 145,
               quantity: 400, daysAgo: 14, prices: [142.10, 143.75], isClosed: true),
        Sample(symbol: "NHPC", pattern: "Bullish Hammer", entry: 85, stopLoss: 83, target: 89,
               quantity: 500, daysAgo: 9, prices: [84.10, 83], isClosed: true),
    ]

    private static func makeContainer() -> ModelContainer {
        do {
            let container = try ModelContainerFactory.make(inMemory: true)
            let context = container.mainContext
            try DataSeeder.seedIfNeeded(in: context)

            let step: TimeInterval = 6 * 3_600
            var openCost = 0.0
            var realized = 0.0

            for sample in samples {
                let entryDate = Date.now.addingTimeInterval(-sample.daysAgo * 86_400)
                let trade = PaperTrade(
                    symbol: sample.symbol,
                    patternType: sample.pattern,
                    entryPrice: sample.entry,
                    stopLoss: sample.stopLoss,
                    targetPrice: sample.target,
                    quantity: sample.quantity,
                    entryDate: entryDate
                )
                // Insert before linking snapshots: the verified order for the inverse and cascade rules.
                context.insert(trade)
                trade.priceHistory.append(PriceSnapshot(price: sample.entry, timestamp: entryDate))
                for (index, price) in sample.prices.enumerated() {
                    let timestamp = entryDate.addingTimeInterval(Double(index + 1) * step)
                    trade.priceHistory.append(PriceSnapshot(price: price, timestamp: timestamp))
                }

                let lastPrice = sample.prices.last ?? sample.entry
                trade.currentPrice = lastPrice
                if sample.isClosed {
                    trade.exitPrice = lastPrice
                    trade.exitDate = entryDate.addingTimeInterval(Double(sample.prices.count) * step)
                    trade.status = lastPrice > sample.entry ? .closedWin : .closedLoss // D5
                    realized += (lastPrice - sample.entry) * Double(sample.quantity)
                } else {
                    openCost += sample.entry * Double(sample.quantity)
                }
            }

            // Preview fixture only — app code changes the wallet exclusively through TradeLedger.
            if let wallet = try context.fetch(FetchDescriptor<VirtualWallet>()).first {
                wallet.availableCash = ((DataSeeder.defaultCapital - openCost + realized) * 100).rounded() / 100
            }
            try context.save()
            return container
        } catch {
            fatalError("PreviewSampleData failed to build: \(error)")
        }
    }
}
