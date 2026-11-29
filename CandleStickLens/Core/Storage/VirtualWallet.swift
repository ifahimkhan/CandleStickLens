import Foundation
import SwiftData

/// The single virtual cash account used for paper trading, created once by `DataSeeder`.
///
/// Holds data only. App code changes it exclusively through `TradeLedger`; `initialCapital` includes top-ups.
@Model
final class VirtualWallet {
    var initialCapital: Double
    var availableCash: Double

    init(initialCapital: Double, availableCash: Double) {
        self.initialCapital = initialCapital
        self.availableCash = availableCash
    }
}
