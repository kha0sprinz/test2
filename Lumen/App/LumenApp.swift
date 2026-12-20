import SwiftUI

@main
struct LumenApp: App {
    @StateObject private var store = AppStore()

    init() {
        // Größerer Bild-Cache, damit Poster beim Scrollen nicht ständig neu geladen werden.
        URLCache.shared = URLCache(memoryCapacity: 120_000_000, diskCapacity: 600_000_000)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .foregroundStyle(Theme.text)
        }
    }
}
