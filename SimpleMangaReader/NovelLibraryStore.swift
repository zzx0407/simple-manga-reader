import Foundation
import Combine

@MainActor
final class NovelLibraryStore: ObservableObject {
    @Published private(set) var progressRecords: [String: NovelProgress] = [:]
    @Published private(set) var bookmarkRecords: [String: [NovelBookmark]] = [:]
    @Published private(set) var noteRecords: [String: [NovelNote]] = [:]

    private let defaults: UserDefaults
    private let progressKey = "SimpleMangaReader.novel.progress.v1"
    private let bookmarksKey = "SimpleMangaReader.novel.bookmarks.v1"
    private let notesKey = "SimpleMangaReader.novel.notes.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: progressKey),
           let decoded = try? JSONDecoder().decode([String: NovelProgress].self, from: data) {
            progressRecords = decoded
        }
        if let data = defaults.data(forKey: bookmarksKey),
           let decoded = try? JSONDecoder().decode([String: [NovelBookmark]].self, from: data) {
            bookmarkRecords = decoded
        }
        if let data = defaults.data(forKey: notesKey),
           let decoded = try? JSONDecoder().decode([String: [NovelNote]].self, from: data) {
            noteRecords = decoded
        }
    }

    func key(for url: URL) -> String {
        url.standardizedFileURL.path
    }

    // MARK: - 进度

    func progress(for url: URL) -> NovelProgress? {
        progressRecords[key(for: url)]
    }

    func progress(forKey key: String) -> NovelProgress? {
        progressRecords[key]
    }

    func saveProgress(for url: URL, chapterIndex: Int, chapterFraction: Double, percent: Int) {
        let key = key(for: url)
        let item = NovelProgress(
            chapterIndex: max(chapterIndex, 0),
            chapterFraction: min(max(chapterFraction, 0), 1),
            percent: min(max(percent, 0), 100),
            updatedAt: Date()
        )
        if let existing = progressRecords[key],
           existing.chapterIndex == item.chapterIndex,
           abs(existing.chapterFraction - item.chapterFraction) < 0.002,
           existing.percent == item.percent {
            return
        }
        progressRecords[key] = item
        persistProgress()
    }

    func resetProgress(for url: URL) {
        let key = key(for: url)
        guard progressRecords[key] != nil else { return }
        progressRecords.removeValue(forKey: key)
        persistProgress()
    }

    // MARK: - 书签

    func bookmarks(for url: URL) -> [NovelBookmark] {
        let key = key(for: url)
        return (bookmarkRecords[key] ?? []).sorted { $0.createdAt > $1.createdAt }
    }

    func addBookmark(for url: URL, chapterIndex: Int, chapterTitle: String, fraction: Double, snippet: String) {
        let key = key(for: url)
        let bookmark = NovelBookmark(
            id: UUID(),
            chapterIndex: chapterIndex,
            chapterTitle: chapterTitle,
            fraction: min(max(fraction, 0), 1),
            snippet: snippet,
            createdAt: Date()
        )
        var list = bookmarkRecords[key] ?? []
        list.append(bookmark)
        bookmarkRecords[key] = list
        persistBookmarks()
    }

    func removeBookmark(for url: URL, id: UUID) {
        let key = key(for: url)
        guard var list = bookmarkRecords[key] else { return }
        list.removeAll { $0.id == id }
        if list.isEmpty {
            bookmarkRecords.removeValue(forKey: key)
        } else {
            bookmarkRecords[key] = list
        }
        persistBookmarks()
    }

    func currentPositionBookmark(for url: URL, chapterIndex: Int, fraction: Double) -> NovelBookmark? {
        let list = bookmarkRecords[key(for: url)] ?? []
        return list.first { bookmark in
            bookmark.chapterIndex == chapterIndex && abs(bookmark.fraction - fraction) < 0.02
        }
    }

    // MARK: - 划线 / 笔记

    func notes(for url: URL) -> [NovelNote] {
        let key = key(for: url)
        return (noteRecords[key] ?? []).sorted { $0.createdAt > $1.createdAt }
    }

    func addNote(
        for url: URL,
        chapterIndex: Int,
        chapterTitle: String,
        quote: String,
        note: String,
        occurrence: Int,
        startOffset: Int
    ) {
        let key = key(for: url)
        let item = NovelNote(
            id: UUID(),
            chapterIndex: chapterIndex,
            chapterTitle: chapterTitle,
            quote: quote,
            note: note,
            occurrence: max(occurrence, 0),
            startOffset: max(startOffset, 0),
            createdAt: Date()
        )
        var list = noteRecords[key] ?? []
        list.append(item)
        noteRecords[key] = list
        persistNotes()
    }

    func updateNote(for url: URL, id: UUID, note: String) {
        let key = key(for: url)
        guard var list = noteRecords[key], let index = list.firstIndex(where: { $0.id == id }) else { return }
        list[index].note = note
        noteRecords[key] = list
        persistNotes()
    }

    func removeNote(for url: URL, id: UUID) {
        let key = key(for: url)
        guard var list = noteRecords[key] else { return }
        list.removeAll { $0.id == id }
        if list.isEmpty {
            noteRecords.removeValue(forKey: key)
        } else {
            noteRecords[key] = list
        }
        persistNotes()
    }

    // MARK: - 备份

    func exportProgress() -> [String: NovelProgress] {
        progressRecords
    }

    func exportBookmarks() -> [String: [NovelBookmark]] {
        bookmarkRecords
    }

    func exportNotes() -> [String: [NovelNote]] {
        noteRecords
    }

    /// 把备份里的记录并进当前数据：进度保留更新时间较新的一条，书签和笔记按 id 去重。
    /// 备份之后新增的内容不会被删掉。
    func mergeBackup(
        progress: [String: NovelProgress],
        bookmarks: [String: [NovelBookmark]],
        notes: [String: [NovelNote]]
    ) {
        var mergedProgress = progressRecords
        for (key, item) in progress {
            if let existing = mergedProgress[key], existing.updatedAt >= item.updatedAt { continue }
            mergedProgress[key] = item
        }
        progressRecords = mergedProgress

        var mergedBookmarks = bookmarkRecords
        for (key, items) in bookmarks {
            var list = mergedBookmarks[key] ?? []
            var existingIDs = Set(list.map(\.id))
            for item in items where !existingIDs.contains(item.id) {
                list.append(item)
                existingIDs.insert(item.id)
            }
            mergedBookmarks[key] = list
        }
        bookmarkRecords = mergedBookmarks

        var mergedNotes = noteRecords
        for (key, items) in notes {
            var list = mergedNotes[key] ?? []
            var existingIDs = Set(list.map(\.id))
            for item in items where !existingIDs.contains(item.id) {
                list.append(item)
                existingIDs.insert(item.id)
            }
            mergedNotes[key] = list
        }
        noteRecords = mergedNotes

        persistProgress()
        persistBookmarks()
        persistNotes()
    }

    // MARK: - 持久化

    private func persistProgress() {
        if let data = try? JSONEncoder().encode(progressRecords) {
            defaults.set(data, forKey: progressKey)
        }
    }

    private func persistBookmarks() {
        if let data = try? JSONEncoder().encode(bookmarkRecords) {
            defaults.set(data, forKey: bookmarksKey)
        }
    }

    private func persistNotes() {
        if let data = try? JSONEncoder().encode(noteRecords) {
            defaults.set(data, forKey: notesKey)
        }
    }
}
