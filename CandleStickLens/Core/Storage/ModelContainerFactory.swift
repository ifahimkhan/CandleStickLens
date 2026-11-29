import Foundation
import SwiftData

/// Builds the app's SwiftData containers. The only place that knows the schema.
enum ModelContainerFactory {
    static let schema = Schema([
        VirtualWallet.self,
        UserRiskProfile.self,
        PaperTrade.self,
        PriceSnapshot.self,
        WatchlistItem.self,
    ])

    /// Creates the container. Pass `inMemory: true` for tests and previews.
    ///
    /// The store is pinned to the app sandbox with `groupContainer: .none` (decision D10). The default,
    /// `.automatic`, may switch to an entitled App Group container — so adding the App Group entitlement for a
    /// future Share Extension could silently open a new, empty store. Moving the store must be a deliberate
    /// migration step, never a side effect of an entitlement change.
    static func make(inMemory: Bool = false) throws -> ModelContainer {
        let configuration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: inMemory,
            groupContainer: .none
        )
        return try ModelContainer(for: schema, configurations: [configuration])
    }
}
