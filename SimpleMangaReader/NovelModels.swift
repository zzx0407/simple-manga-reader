import Foundation

enum NovelFormat: String {
    case txt
    case epub
}

struct NovelChapter: Identifiable, Equatable {
    let id: Int
    var title: String
    var plainText: String
    /// EPUB 正文 body 的 HTML（自定义排版用）；TXT 为 nil。
    var customHTMLBody: String?
    /// TXT 的段落（已去除空行）。
    var paragraphs: [String]?
    /// EPUB 原始 XHTML 文件（原书排版直接用 WKWebView 打开）。
    var originalFileURL: URL?

    init(
        id: Int,
        title: String,
        plainText: String,
        customHTMLBody: String? = nil,
        paragraphs: [String]? = nil,
        originalFileURL: URL? = nil
    ) {
        self.id = id
        self.title = title
        self.plainText = plainText
        self.customHTMLBody = customHTMLBody
        self.paragraphs = paragraphs
        self.originalFileURL = originalFileURL
    }
}

struct NovelTOCItem: Identifiable, Hashable {
    let id: Int
    var title: String
    var chapterIndex: Int
    var anchor: String?
    var depth: Int
}

struct NovelBook: Equatable {
    let url: URL
    let format: NovelFormat
    var title: String
    var author: String?
    var chapters: [NovelChapter]
    var toc: [NovelTOCItem]
    /// EPUB 解压目录，退出阅读器时清理。
    var extractedDir: URL?

    var totalCharacters: Int {
        chapters.reduce(0) { $0 + max($1.plainText.count, 0) }
    }

    var readAccessDir: URL {
        extractedDir ?? url.deletingLastPathComponent()
    }
}

struct NovelProgress: Codable, Equatable {
    var chapterIndex: Int
    var chapterFraction: Double
    var percent: Int
    var updatedAt: Date
}

struct NovelBookmark: Codable, Identifiable, Equatable {
    var id: UUID
    var chapterIndex: Int
    var chapterTitle: String
    var fraction: Double
    var snippet: String
    var createdAt: Date
}

struct NovelNote: Codable, Identifiable, Equatable {
    var id: UUID
    var chapterIndex: Int
    var chapterTitle: String
    var quote: String
    var note: String
    var occurrence: Int
    var startOffset: Int
    var createdAt: Date
}

struct NovelWebFile: Equatable {
    let key: String
    let url: URL
    let readDir: URL
    let isOriginal: Bool
}

enum NovelBookLoaderError: LocalizedError {
    case unsupportedFormat(String)
    case emptyText
    case emptyEPUB

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat(let ext):
            return "暂不支持 .\(ext) 格式，目前支持 TXT 和 EPUB。"
        case .emptyText:
            return "这个文本文件是空的，或者无法识别编码。"
        case .emptyEPUB:
            return "这本 EPUB 里没有找到可阅读的文字章节（可能是图片漫画或带 DRM）。"
        }
    }
}