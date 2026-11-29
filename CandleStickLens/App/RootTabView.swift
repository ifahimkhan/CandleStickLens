import SwiftData
import SwiftUI

/// The app's top-level tabs, in display order.
enum AppTab: Hashable {
    case scanner, portfolio, settings
}

/// Root navigation.
///
/// Each tab's root view owns its own `NavigationStack`; this view hosts those roots directly and never
/// wraps them in a second stack.
struct RootTabView: View {
    @State private var selection: AppTab = .scanner

    var body: some View {
        TabView(selection: $selection) {
            ScannerView()
                .tabItem { Label("Scanner", systemImage: "viewfinder") }
                .tag(AppTab.scanner)

            PortfolioDashboardView()
                .tabItem { Label("Portfolio", systemImage: "chart.line.uptrend.xyaxis") }
                .tag(AppTab.portfolio)

            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(AppTab.settings)
        }
    }
}

#Preview {
    RootTabView()
        .modelContainer(PreviewSampleData.shared)
}
