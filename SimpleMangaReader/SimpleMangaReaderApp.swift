import SwiftUI

@main
struct SimpleMangaReaderApp: App {
    @StateObject private var settings = ReaderSettings()
    @StateObject private var history = ReadingHistoryStore()
    @StateObject private var covers = CoverStore()
    @StateObject private var bookmarks = BookmarkStore()
    @StateObject private var novelSettings = NovelSettingsStore()
    @StateObject private var novelLibrary = NovelLibraryStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(settings)
                .environmentObject(history)
                .environmentObject(covers)
                .environmentObject(bookmarks)
                .environmentObject(novelSettings)
                .environmentObject(novelLibrary)
        }
    }
}