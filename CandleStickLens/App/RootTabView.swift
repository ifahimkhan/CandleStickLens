import SwiftData
import SwiftUI

/// The app's top-level tabs, in display order.
enum AppTab: Hashable {
    case scanner, market, portfolio, settings
}

/// Root navigation, and the market-data lifecycle: load the cache and sync at launch, check again whenever the app
/// returns to the foreground (at most one automatic sync a day — `MarketSyncPolicy`).
///
/// Each tab's root view owns its own `NavigationStack`; this view hosts those roots directly and never
/// wraps them in a second stack.
struct RootTabView: View {
    @Environment(MarketStore.self) private var market: MarketStore?
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @State private var selection: AppTab = .scanner

    var body: some View {
        TabView(selection: $selection) {
            ScannerView()
                .tabItem { Label("Scanner", systemImage: "viewfinder") }
                .tag(AppTab.scanner)

            MarketWatchView()
                .tabItem { Label("Market", systemImage: "chart.bar.xaxis") }
                .tag(AppTab.market)

            PortfolioDashboardView()
                .tabItem { Label("Portfolio", systemImage: "chart.line.uptrend.xyaxis") }
                .tag(AppTab.portfolio)
                .badge(market?.update?.crossings.count ?? 0)

            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(AppTab.settings)
        }
        .task { await market?.start(context: modelContext) }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, let market else { return }
            Task { await market.syncIfDue(context: modelContext) }
        }
    }
}

#Preview {
    RootTabView()
        .environment(MarketStore.preview)
        .modelContainer(PreviewSampleData.shared)
}
