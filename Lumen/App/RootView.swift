import SwiftUI

struct RootView: View {
    var body: some View {
        TabView {
            HomeView()
                .tabItem { Label("Start", systemImage: "house") }
            SearchView()
                .tabItem { Label("Suche", systemImage: "magnifyingglass") }
            LiveTVView()
                .tabItem { Label("Live-TV", systemImage: "tv") }
            SettingsView()
                .tabItem { Label("Einstellungen", systemImage: "gearshape") }
        }
        .tint(Theme.accent)
    }
}
