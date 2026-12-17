import Foundation

enum TXTNovelLoader {
    static let defaultChapterPattern =
        "^(?:第[零一二三四五六七八九十百千万两0-9]+[章节回卷部集篇]|序章|楔子|引子|尾声|后记|番外)[^\\n]{0,40}$"

    static func load(url: URL, rules: NovelParseRules) throws -> NovelBook {
        let data = try Data(contentsOf: url)
        var text = try NovelTextUtilities.decodeText(data)
        if rules.replacementsEnabled && !rules.replacements.isEmpty {
            text = NovelTextUtilities.applyReplacementRules(text, rules: rules.replacements)
        }
        let trimmedAll = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedAll.isEmpty else { throw NovelBookLoaderError.emptyText }

        let customPattern = rules.customChapterRegex.trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern: String
        if rules.useCustomChapterRegex && !customPattern.isEmpty && NovelTextUtilities.isValidRegex(customPattern) {
            pattern = customPattern
        } else {
            pattern = defaultChapterPattern
        }
        let regex = try? NSRegularExpression(pattern: pattern, options: [])

        var rawChapters: [(title: String, lines: [String])] = []
        var preamble: [String] = []
        var currentTitle: String?
        var currentLines: [String] = []

        for rawLine in text.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if let regex, isChapterTitleLine(line, regex: regex) {
                if let title = currentTitle {
                    rawChapters.append((title, currentLines))
                    currentLines = []
                }
                currentTitle = line
            } else if currentTitle == nil {
                if !line.isEmpty { preamble.append(line) }
            } else if !line.isEmpty {
                currentLines.append(line)
            }
        }
        if let title = currentTitle {
            rawChapters.append((title, currentLines))
        }

        var chapters: [NovelChapter] = []
        if rawChapters.isEmpty {
            let lines = text
                .components(separatedBy: "\n")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            let chunks = chunkLines(lines, maxCharacters: 6000)
            if chunks.count == 1 {
                chapters.append(makeChapter(id: 0, title: "全文", lines: chunks[0]))
            } else {
                for (index, chunk) in chunks.enumerated() {
                    chapters.append(makeChapter(id: index, title: "第 \(index + 1) 部分", lines: chunk))
                }
            }
        } else {
            if !preamble.isEmpty {
                chapters.append(makeChapter(id: 0, title: "前言", lines: preamble))
            }
            for item in rawChapters {
                chapters.append(makeChapter(id: chapters.count, title: item.title, lines: item.lines))
            }
        }

        guard !chapters.isEmpty else { throw NovelBookLoaderError.emptyText }
        let toc = chapters.map { chapter in
            NovelTOCItem(id: chapter.id, title: chapter.title, chapterIndex: chapter.id, anchor: nil, depth: 0)
        }
        return NovelBook(
            url: url,
            format: .txt,
            title: url.deletingPathExtension().lastPathComponent,
            author: nil,
            chapters: chapters,
            toc: toc,
            extractedDir: nil
        )
    }

    private static func isChapterTitleLine(_ line: String, regex: NSRegularExpression) -> Bool {
        guard !line.isEmpty else { return false }
        let ns = line as NSString
        guard ns.length <= 120 else { return false }
        let range = NSRange(location: 0, length: ns.length)
        return regex.firstMatch(in: line, options: [], range: range) != nil
    }

    private static func makeChapter(id: Int, title: String, lines: [String]) -> NovelChapter {
        let paragraphs = lines
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let plain = paragraphs.joined(separator: "\n")
        return NovelChapter(
            id: id,
            title: title.isEmpty ? "未命名章节" : title,
            plainText: plain,
            customHTMLBody: nil,
            paragraphs: paragraphs,
            originalFileURL: nil
        )
    }

    private static func chunkLines(_ lines: [String], maxCharacters: Int) -> [[String]] {
        var chunks: [[String]] = []
        var current: [String] = []
        var count = 0
        for line in lines {
            if !current.isEmpty && count + line.count > maxCharacters {
                chunks.append(current)
                current = []
                count = 0
            }
            current.append(line)
            count += line.count
        }
        if !current.isEmpty {
            chunks.append(current)
        }
        return chunks
    }
}