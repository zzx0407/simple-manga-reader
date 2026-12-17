import SwiftUI
import UniformTypeIdentifiers

struct ReaderBackup: Codable {
    var version: Int
    var exportedAt: Date
    var history: [String: ReadingRecord]
    var bookmarks: [String: [Int]]

    init(
        version: Int = 1,
        exportedAt: Date = Date(),
        history: [String: ReadingRecord],
        bookmarks: [String: [Int]]
    ) {
        self.version = version
        self.exportedAt = exportedAt
        self.history = history
        self.bookmarks = bookmarks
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