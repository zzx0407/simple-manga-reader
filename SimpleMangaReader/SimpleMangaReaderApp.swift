import SwiftUI

@main
struct SimpleMangaReaderApp: App {
    @StateObject private var settings = ReaderSettings()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(settings)
        }
    }
}