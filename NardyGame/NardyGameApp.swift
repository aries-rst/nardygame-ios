import SwiftUI

/// Arabic and Persian read from right to left; the board itself always stays the same way round.
struct RootView: View {
    @ObservedObject private var lang = AppLang.shared
    var body: some View {
        ContentView().environment(\.layoutDirection, lang.direction)
    }
}

@main
struct NardyGameApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}
