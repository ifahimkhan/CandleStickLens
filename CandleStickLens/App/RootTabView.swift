import SwiftUI

/// The app's top-level tabs, in display order.
enum AppTab: Hashable {
    case scanner, portfolio, settings
}

/// Root navigation.
///
/// Each tab's root view owns its own `NavigationStack`; this view hosts those roots directly and never
/// wraps them in a second stack. Feature prompts replace one `PlaceholderTab` line each.
struct RootTabView: View {
    @State private var selection: AppTab = .scanner

    var body: some View {
        TabView(selection: $selection) {
            PlaceholderTab(title: "Scanner")
                .tabItem { Label("Scanner", systemImage: "viewfinder") }
                .tag(AppTab.scanner)

            PlaceholderTab(title: "Portfolio")
                .tabItem { Label("Portfolio", systemImage: "chart.line.uptrend.xyaxis") }
                .tag(AppTab.portfolio)

            PlaceholderTab(title: "Settings")
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(AppTab.settings)
        }
    }
}

/// Temporary tab content until the feature screens exist.
private struct PlaceholderTab: View {
    let title: String

    var body: some View {
        NavigationStack {
            ContentUnavailableView(
                "Coming soon",
                systemImage: "hammer",
                description: Text("\(title) is being built.")
            )
            .navigationTitle(title)
        }
    }
}

#Preview {
    RootTabView()
}
