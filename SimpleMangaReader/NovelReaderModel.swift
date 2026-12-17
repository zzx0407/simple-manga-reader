import Foundation
import Combine

@MainActor
final class NovelReaderModel: ObservableObject {
    enum Phase: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    @Published var phase: Phase = .idle
    @Published var book: NovelBook?
    @Published var chapterIndex: Int = 0

    let viewTempDir: URL = FileManager.default.temporaryDirectory
        .appendingPathComponent("novel-view-\(UUID().uuidString)", isDirectory: true)

    private var viewCounter = 0
    private var loadGeneration = 0

    var currentChapter: NovelChapter? {
        guard let book, chapterIndex >= 0, chapterIndex < book.chapters.count else { return nil }
        return book.chapters[chapterIndex]
    }

    func load(url: URL, rules: NovelParseRules) async {
        loadGeneration += 1
        let generation = loadGeneration
        cleanupFilesOnly()
        book = nil
        phase = .loading

        do {
            let loaded = try await Task.detached(priority: .userInitiated) { () throws -> NovelBook in
                let ext = url.pathExtension.lowercased()
                switch ext {
                case "txt":
                    return try TXTNovelLoader.load(url: url, rules: rules)
                case "epub":
                    return try EPUBNovelLoader.load(url: url)
                default:
                    throw NovelBookLoaderError.unsupportedFormat(ext)
                }
            }.value
            guard generation == loadGeneration else {
                if let dir = loaded.extractedDir {
                    try? FileManager.default.removeItem(at: dir)
                }
                return
            }
            book = loaded
            phase = .loaded
        } catch {
            guard generation == loadGeneration else { return }
            book = nil
            phase = .failed(error.localizedDescription)
        }
    }

    func cleanupFilesOnly() {
        if let dir = book?.extractedDir {
            try? FileManager.default.removeItem(at: dir)
        }
        try? FileManager.default.removeItem(at: viewTempDir)
    }

    func cleanup() {
        cleanupFilesOnly()
        book = nil
        phase = .idle
    }

    func makeViewFileURL(in directory: URL?) -> URL? {
        let dir = directory ?? viewTempDir
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            return nil
        }
        viewCounter += 1
        return dir.appendingPathComponent("__novel_view_\(viewCounter).html")
    }
}