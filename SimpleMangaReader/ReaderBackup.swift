import SwiftUI
import UniformTypeIdentifiers

struct ReaderBackup: Codable {
    var version: Int
    var exportedAt: Date
    var history: [String: ReadingRecord]
    var bookmarks: [String: [Int]]
    /// 小说阅读进度 / 书签 / 划线笔记；旧版备份里没有这些字段，恢复时跳过。
    var novelProgress: [String: NovelProgress]?
    var novelBookmarks: [String: [NovelBookmark]]?
    var novelNotes: [String: [NovelNote]]?

    init(
        version: Int = 2,
        exportedAt: Date = Date(),
        history: [String: ReadingRecord],
        bookmarks: [String: [Int]],
        novelProgress: [String: NovelProgress]? = nil,
        novelBookmarks: [String: [NovelBookmark]]? = nil,
        novelNotes: [String: [NovelNote]]? = nil
    ) {
        self.version = version
        self.exportedAt = exportedAt
        self.history = history
        self.bookmarks = bookmarks
        self.novelProgress = novelProgress
        self.novelBookmarks = novelBookmarks
        self.novelNotes = novelNotes
    }
}

struct ReaderBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
