//
//  CandleStickLensApp.swift
//  CandleStickLens
//
//  Created by apple on 11/29/26.
//

import SwiftData
import SwiftUI

@main
struct CandleStickLensApp: App {
    let container: ModelContainer
    /// Market data synced from the owner's GitHub scanner repo (D16), shared by every tab. When the app only hosts
    /// the unit tests it gets no service, so test runs never touch the network.
    @State private var market = MarketStore(service: CandleStickLensApp.isHostingTests ? nil : .live())

    /// `true` when XCTest launched the app as the host of the unit-test bundle.
    private static var isHostingTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    init() {
        do {
            container = try ModelContainerFactory.make()
            try DataSeeder.seedIfNeeded(in: container.mainContext)
        } catch {
            // Without its store the app cannot do anything useful; fail loudly with the underlying cause.
            fatalError("Unable to open the CandleStickLens data store: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environment(market)
        }
        .modelContainer(container)
    }
}
