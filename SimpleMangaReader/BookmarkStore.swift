import Foundation
import Combine

/// 每本漫画（按文件路径区分）记录的书签页码，页码为 0 开始的原始页索引。
@MainActor
final class BookmarkStore: ObservableObject {
    @Published private(set) var bookmarks: [String: [Int]] = [:]

    private let defaults: UserDefaults
    private let storageKey = "SimpleMangaReader.bookmarks.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode([String: [Int]].self, from: data) {
            bookmarks = decoded
        }
    }

    func pages(for key: String) -> [Int] {
        (bookmarks[key] ?? []).sorted()
    }

    func isBookmarked(key: String, page: Int) -> Bool {
        bookmarks[key]?.contains(page) ?? false
    }

    func toggle(key: String, page: Int) {
        var set = Set(bookmarks[key] ?? [])
        if set.contains(page) {
            set.remove(page)
        } else {
            set.insert(page)
        }
        if set.isEmpty {
            bookmarks.removeValue(forKey: key)
        } else {
            bookmarks[key] = set.sorted()
        }
        persist()
    }

    func remove(key: String, page: Int) {
        guard var pages = bookmarks[key] else { return }
        pages.removeAll { $0 == page }
        if pages.isEmpty {
            bookmarks.removeValue(forKey: key)
        } else {
            bookmarks[key] = pages
        }
        persist()
    }

    func exportBookmarks() -> [String: [Int]] {
        bookmarks
    }

    func replaceAll(_ newBookmarks: [String: [Int]]) {
        bookmarks = newBookmarks
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(bookmarks) {
            defaults.set(data, forKey: storageKey)
        }
    }
}