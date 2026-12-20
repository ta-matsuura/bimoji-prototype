import SwiftUI

@main
struct BimojiApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.light)
                .persistentSystemOverlays(.hidden)
        }
    }
}
