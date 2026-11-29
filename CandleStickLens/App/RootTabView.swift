import SwiftData
import SwiftUI

/// The app's top-level tabs, in display order (D21).
enum AppTab: Hashable {
    case watchlist, orders, portfolio, scanner, account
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
    @State private var selection: AppTab = .watchlist

    var body: some View {
        TabView(selection: $selection) {
            WatchlistView()
                .tabItem { Label("Watchlist", systemImage: "bookmark") }
                .tag(AppTab.watchlist)

            OrdersView()
                .tabItem { Label("Orders", systemImage: "doc.text") }
                .tag(AppTab.orders)

            PortfolioView()
                .tabItem { Label("Portfolio", systemImage: "briefcase") }
                .tag(AppTab.portfolio)
                .badge(market?.update?.crossings.count ?? 0)

            ScannerView()
                .tabItem { Label("Scanner", systemImage: "viewfinder") }
                .tag(AppTab.scanner)

            AccountView()
                .tabItem { Label("Account", systemImage: "person.crop.circle") }
                .tag(AppTab.account)
        }
        .tint(Theme.accent)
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
