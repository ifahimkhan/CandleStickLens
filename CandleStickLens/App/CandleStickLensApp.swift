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
        }
        .modelContainer(container)
    }
}
