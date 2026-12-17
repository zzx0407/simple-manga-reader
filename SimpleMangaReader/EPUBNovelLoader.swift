import Foundation
import ZIPFoundation

enum EPUBNovelLoader {
    private struct ManifestItem {
        let id: String
        let href: String
        let mediaType: String
        let properties: String
        let path: String
    }

    static func load(url: URL) throws -> NovelBook {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("novel-epub-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try FileManager.default.unzipItem(at: url, to: dir)
            let book = try parseBook(url: url, extractedDir: dir)
            return book
        } catch {
            try? FileManager.default.removeItem(at: dir)
            throw error
        }
    }

    private static func parseBook(url: URL, extractedDir dir: URL) throws -> NovelBook {
        let fileMap = collectFiles(in: dir)
        guard let containerRel = fileMap["meta-inf/container.xml"],
              let containerXML = readXMLText(dir: dir, relativePath: containerRel) else {
            throw NovelBookLoaderError.emptyEPUB
        }
        guard let opfRaw = firstMatch(containerXML, pattern: "full-path\\s*=\\s*[\"']([^\"']+)[\"']"),
              let opfRel = actualPath(for: normalizePath(opfRaw), in: fileMap),
              let opfXML = readXMLText(dir: dir, relativePath: opfRel) else {
            throw NovelBookLoaderError.emptyEPUB
        }
        let opfPath = normalizePath(opfRaw)

        let metaTitle = firstMatch(opfXML, pattern: "<dc:title\\b[^>]*>([\\s\\S]*?)</dc:title>")
            .map { NovelTextUtilities.stripHTMLTags($0) } ?? ""
        let metaAuthor = firstMatch(opfXML, pattern: "<dc:creator\\b[^>]*>([\\s\\S]*?)</dc:creator>")
            .map { NovelTextUtilities.stripHTMLTags($0) } ?? ""
        let bookTitle = metaTitle.isEmpty ? url.deletingPathExtension().lastPathComponent : metaTitle

        // manifest
        var manifest: [String: ManifestItem] = [:]
        var manifestOrder: [ManifestItem] = []
        for tag in regexMatches(opfXML, pattern: "<item\\b[^>]*>") {
            let attrs = parseAttributes(tag)
            guard let id = attrs["id"], let href = attrs["href"] else { continue }
            let item = ManifestItem(
                id: id,
                href: href,
                mediaType: attrs["media-type"] ?? "",
                properties: attrs["properties"] ?? "",
                path: resolvePath(href, relativeTo: opfPath)
            )
            manifest[id] = item
            manifestOrder.append(item)
        }
        guard !manifest.isEmpty else { throw NovelBookLoaderError.emptyEPUB }

        // spine
        var spineItems: [ManifestItem] = []
        for tag in regexMatches(opfXML, pattern: "<itemref\\b[^>]*>") {
            let attrs = parseAttributes(tag)
            let idref = attrs["idref"] ?? attrs["id"] ?? ""
            guard let item = manifest[idref], isHTMLItem(item) else { continue }
            if actualPath(for: item.path, in: fileMap) != nil {
                spineItems.append(item)
            }
        }
        if spineItems.isEmpty {
            spineItems = manifestOrder.filter { item in
                isHTMLItem(item) && actualPath(for: item.path, in: fileMap) != nil
            }
        }
        guard !spineItems.isEmpty else { throw NovelBookLoaderError.emptyEPUB }

        // chapters
        var chapters: [NovelChapter] = []
        var pathToChapter: [String: Int] = [:]
        for item in spineItems {
            guard let rel = actualPath(for: item.path, in: fileMap),
                  let rawHTML = readXMLText(dir: dir, relativePath: rel) else { continue }
            let bodyHTML = extractBodyInnerHTML(from: rawHTML) ?? rawHTML
            let sanitized = sanitizeBodyHTML(bodyHTML)
            let plain = NovelTextUtilities.htmlToPlainText(sanitized)
            let index = chapters.count
            let heading = extractHeading(from: sanitized) ?? "第 \(index + 1) 节"
            let fileURL = dir.appendingPathComponent(rel)
            chapters.append(NovelChapter(
                id: index,
                title: heading,
                plainText: plain,
                customHTMLBody: sanitized,
                paragraphs: nil,
                originalFileURL: fileURL
            ))
            pathToChapter[normalizePath(item.path).lowercased()] = index
        }
        guard !chapters.isEmpty else { throw NovelBookLoaderError.emptyEPUB }

        // 只要不是纯图片书，就允许打开；纯图片或无文字也无插图时认为没有文字内容
        let hasReadableContent = chapters.contains { chapter in
            !chapter.plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            (chapter.customHTMLBody ?? "").range(of: "<img", options: .caseInsensitive) != nil ||
            (chapter.customHTMLBody ?? "").range(of: "<svg", options: .caseInsensitive) != nil ||
            (chapter.customHTMLBody ?? "").range(of: "<image", options: .caseInsensitive) != nil
        }
        guard hasReadableContent else { throw NovelBookLoaderError.emptyEPUB }

        // TOC
        var toc = parseEPUB3Navigation(
            manifestOrder: manifestOrder,
            dir: dir,
            fileMap: fileMap,
            pathToChapter: pathToChapter
        )
        if toc.isEmpty {
            toc = parseNCXTOC(
                opfXML: opfXML,
                manifestOrder: manifestOrder,
                opfPath: opfPath,
                dir: dir,
                fileMap: fileMap,
                pathToChapter: pathToChapter
            )
        }
        if toc.isEmpty {
            toc = chapters.map { chapter in
                NovelTOCItem(
                    id: chapter.id,
                    title: chapter.title,
                    chapterIndex: chapter.id,
                    anchor: nil,
                    depth: 0
                )
            }
        } else {
            // 补上 TOC 没覆盖到的章节
            let covered = Set(toc.map { $0.chapterIndex })
            var nextID = (toc.map { $0.id }.max() ?? -1) + 1
            for chapter in chapters where !covered.contains(chapter.id) {
                toc.append(NovelTOCItem(
                    id: nextID,
                    title: chapter.title,
                    chapterIndex: chapter.id,
                    anchor: nil,
                    depth: 0
                ))
                nextID += 1
            }
            // 用 TOC 的第一条标题校正章节标题
            for index in chapters.indices {
                if let title = toc.first(where: { $0.chapterIndex == index })?.title,
                   !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    chapters[index].title = title
                }
            }
        }

        return NovelBook(
            url: url,
            format: .epub,
            title: bookTitle,
            author: metaAuthor.isEmpty ? nil : metaAuthor,
            chapters: chapters,
            toc: toc,
            extractedDir: dir
        )
    }

    // MARK: - EPUB 3 Navigation

    private static func parseEPUB3Navigation(
        manifestOrder: [ManifestItem],
        dir: URL,
        fileMap: [String: String],
        pathToChapter: [String: Int]
    ) -> [NovelTOCItem] {
        guard let navItem = manifestOrder.first(where: { item in
            item.properties.lowercased().split(separator: " ").map(String.init).contains("nav")
        }) ?? manifestOrder.first(where: { item in
            item.mediaType.lowercased().contains("html") && item.href.lowercased().contains("nav")
        }) else { return [] }
        guard let rel = actualPath(for: navItem.path, in: fileMap),
              let navHTML = readXMLText(dir: dir, relativePath: rel) else { return [] }

        let navBlocks = regexMatches(navHTML, pattern: "(?is)<nav\\b[^>]*>[\\s\\S]*?</nav\\s*>")
        let tocBlock = navBlocks.first(where: { block in
            let opening = String(block.prefix(while: { $0 != ">" }))
            return opening.lowercased().contains("toc")
        }) ?? navBlocks.first
        guard let block = tocBlock else { return [] }

        var items: [NovelTOCItem] = []
        let anchorTags = regexMatches(block, pattern: "(?is)<a\\b[^>]*href\\s*=\\s*[\"']([^\"']+)[\"'][^>]*>([\\s\\S]*?)</a\\s*>")
        // 需要同时拿到 href 和 label，单独重新匹配
        let regex = try? NSRegularExpression(pattern: "(?is)<a\\b([^>]*)>([\\s\\S]*?)</a\\s*>", options: [])
        _ = anchorTags
        guard let regex else { return [] }
        let ns = block as NSString
        let matches = regex.matches(in: block, options: [], range: NSRange(location: 0, length: ns.length))
        var nextID = 0
        for match in matches {
            guard match.numberOfRanges >= 3 else { continue }
            let attrText = ns.substring(with: match.range(at: 1))
            let attrs = parseAttributes("<a \(attrText)>")
            guard let href = attrs["href"] else { continue }
            let label = NovelTextUtilities.stripHTMLTags(ns.substring(with: match.range(at: 2)))
            guard !label.isEmpty else { continue }
            guard let target = resolveHref(href, baseFile: navItem.path, pathToChapter: pathToChapter) else { continue }
            items.append(NovelTOCItem(
                id: nextID,
                title: label,
                chapterIndex: target.chapterIndex,
                anchor: target.anchor,
                depth: 0
            ))
            nextID += 1
        }
        return items
    }

    // MARK: - EPUB 2 NCX

    private static func parseNCXTOC(
        opfXML: String,
        manifestOrder: [ManifestItem],
        opfPath: String,
        dir: URL,
        fileMap: [String: String],
        pathToChapter: [String: Int]
    ) -> [NovelTOCItem] {
        let ncxItem = manifestOrder.first(where: { item in
            item.id.lowercased() == "ncx" ||
            item.mediaType.lowercased().contains("dtbncx") ||
            item.href.lowercased().hasSuffix(".ncx")
        })
        guard let ncxItem,
              let rel = actualPath(for: ncxItem.path, in: fileMap),
              let ncxXML = readXMLText(dir: dir, relativePath: rel) else { return [] }

        let pattern = "(?is)<text\\b[^>]*>([\\s\\S]*?)</text\\s*>\\s*</navLabel\\s*>\\s*<content\\b[^>]*\\bsrc\\s*=\\s*[\"']([^\"']+)[\"']"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return [] }
        let ns = ncxXML as NSString
        let matches = regex.matches(in: ncxXML, options: [], range: NSRange(location: 0, length: ns.length))
        var items: [NovelTOCItem] = []
        var nextID = 0
        for match in matches {
            guard match.numberOfRanges >= 3 else { continue }
            let rawLabel = ns.substring(with: match.range(at: 1))
            let rawSrc = ns.substring(with: match.range(at: 2))
            let label = NovelTextUtilities.stripHTMLTags(rawLabel)
            guard !label.isEmpty else { continue }
            guard let target = resolveHref(rawSrc, baseFile: ncxItem.path, pathToChapter: pathToChapter) else { continue }
            items.append(NovelTOCItem(
                id: nextID,
                title: label,
                chapterIndex: target.chapterIndex,
                anchor: target.anchor,
                depth: 0
            ))
            nextID += 1
        }
        return items
    }

    private struct ResolvedTarget {
        let chapterIndex: Int
        let anchor: String?
    }

    private static func resolveHref(
        _ href: String,
        baseFile: String,
        pathToChapter: [String: Int]
    ) -> ResolvedTarget? {
        let decoded = NovelTextUtilities.decodeHTMLEntities(href).trimmingCharacters(in: .whitespacesAndNewlines)
        let hashParts = decoded.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
        let pathPart = String(hashParts.first ?? "").components(separatedBy: "?").first ?? ""
        let anchorRaw = hashParts.count > 1 ? String(hashParts[1]) : ""
        let anchor = anchorRaw.isEmpty ? nil : (anchorRaw.removingPercentEncoding ?? anchorRaw)
        let resolvedPath: String
        if pathPart.isEmpty {
            resolvedPath = normalizePath(baseFile)
        } else {
            resolvedPath = resolvePath(pathPart, relativeTo: baseFile)
        }
        guard let chapterIndex = pathToChapter[resolvedPath.lowercased()] else { return nil }
        return ResolvedTarget(chapterIndex: chapterIndex, anchor: anchor)
    }

    // MARK: - HTML helpers

    private static func isHTMLItem(_ item: ManifestItem) -> Bool {
        let ext = (item.path as NSString).pathExtension.lowercased()
        let mt = item.mediaType.lowercased()
        return mt.contains("html") || mt.contains("xhtml") || ext == "xhtml" || ext == "html" || ext == "htm"
    }

    private static func extractBodyInnerHTML(from html: String) -> String? {
        firstMatch(html, pattern: "(?is)<body\\b[^>]*>([\\s\\S]*?)</body\\s*>")
    }

    private static func sanitizeBodyHTML(_ html: String) -> String {
        var result = NovelTextUtilities.replaceRegex(html, pattern: "(?is)<script\\b[^>]*>[\\s\\S]*?</script\\s*>", with: "")
        result = NovelTextUtilities.replaceRegex(result, pattern: "(?is)<style\\b[^>]*>[\\s\\S]*?</style\\s*>", with: "")
        result = NovelTextUtilities.replaceRegex(result, pattern: "(?is)<noscript\\b[^>]*>[\\s\\S]*?</noscript\\s*>", with: "")
        result = NovelTextUtilities.replaceRegex(
            result,
            pattern: "\\s+on[a-zA-Z]+\\s*=\\s*(?:\"[^\"]*\"|'[^']*'|[^\\s>]+)",
            with: ""
        )
        result = NovelTextUtilities.replaceRegex(
            result,
            pattern: "(?i)(href|src)\\s*=\\s*([\"'])javascript:[^\"']*\\2",
            with: "$1=$2#$2"
        )
        return result
    }

    private static func extractHeading(from html: String) -> String? {
        if let raw = firstMatch(html, pattern: "(?is)<h[1-3]\\b[^>]*>([\\s\\S]*?)</h[1-3]\\s*>") {
            let cleaned = NovelTextUtilities.stripHTMLTags(raw)
            if !cleaned.isEmpty { return String(cleaned.prefix(80)) }
        }
        return nil
    }

    // MARK: - Files / XML

    private static func collectFiles(in dir: URL) -> [String: String] {
        var map: [String: String] = [:]
        let rootPath = dir.standardizedFileURL.path
        guard let enumerator = FileManager.default.enumerator(
            at: dir,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return map }
        for case let fileURL as URL in enumerator {
            let isFile = (try? fileURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) ?? false
            guard isFile else { continue }
            let fullPath = fileURL.standardizedFileURL.path
            guard fullPath.hasPrefix(rootPath + "/") else { continue }
            let rawRel = String(fullPath.dropFirst(rootPath.count + 1))
            let normalized = normalizePath(rawRel)
            map[normalized.lowercased()] = rawRel
        }
        return map
    }

    private static func actualPath(for normalizedPath: String, in map: [String: String]) -> String? {
        map[normalizePath(normalizedPath).lowercased()]
    }

    private static func readXMLText(dir: URL, relativePath: String) -> String? {
        let url = dir.appendingPathComponent(relativePath)
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
        if data.starts(with: [0xEF, 0xBB, 0xBF]) {
            if let text = String(data: Data(data.dropFirst(3)), encoding: .utf8) { return text }
        }
        if let text = String(data: data, encoding: .utf8) { return text }
        if data.starts(with: [0xFF, 0xFE]), let text = String(data: data, encoding: .utf16LittleEndian) { return text }
        if data.starts(with: [0xFE, 0xFF]), let text = String(data: data, encoding: .utf16BigEndian) { return text }
        if let text = try? NovelTextUtilities.decodeText(data) { return text }
        return String(decoding: data, as: UTF8.self)
    }

    private static func normalizePath(_ path: String) -> String {
        let decoded = path.removingPercentEncoding ?? path
        let replaced = decoded.replacingOccurrences(of: "\\", with: "/")
        var comps: [String] = []
        for comp in replaced.split(separator: "/") {
            let s = String(comp)
            if s.isEmpty || s == "." { continue }
            if s == ".." {
                if !comps.isEmpty { comps.removeLast() }
                continue
            }
            comps.append(s)
        }
        return comps.joined(separator: "/")
    }

    private static func resolvePath(_ href: String, relativeTo baseFilePath: String) -> String {
        let decoded = NovelTextUtilities.decodeHTMLEntities(href)
        let pathOnly = decoded.components(separatedBy: "#").first?.components(separatedBy: "?").first ?? decoded
        if pathOnly.hasPrefix("/") {
            return normalizePath(String(pathOnly.dropFirst()))
        }
        let baseDir = (normalizePath(baseFilePath) as NSString).deletingLastPathComponent
        if baseDir.isEmpty {
            return normalizePath(pathOnly)
        }
        return normalizePath(baseDir + "/" + pathOnly)
    }

    private static func regexMatches(_ text: String, pattern: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return [] }
        let ns = text as NSString
        let range = NSRange(location: 0, length: ns.length)
        return regex.matches(in: text, options: [], range: range).map { ns.substring(with: $0.range) }
    }

    private static func firstMatch(
        _ text: String,
        pattern: String,
        group: Int = 1,
        options: NSRegularExpression.Options = [.caseInsensitive, .dotMatchesLineSeparators]
    ) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
        let ns = text as NSString
        let range = NSRange(location: 0, length: ns.length)
        guard let match = regex.firstMatch(in: text, options: [], range: range),
              match.numberOfRanges > group,
              match.range(at: group).location != NSNotFound else { return nil }
        return ns.substring(with: match.range(at: group))
    }

    private static func parseAttributes(_ tag: String) -> [String: String] {
        let pattern = "([A-Za-z_:][A-Za-z0-9_.:-]*)\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)')"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return [:] }
        let ns = tag as NSString
        let range = NSRange(location: 0, length: ns.length)
        var result: [String: String] = [:]
        for match in regex.matches(in: tag, options: [], range: range) {
            guard match.numberOfRanges >= 3 else { continue }
            let key = ns.substring(with: match.range(at: 1)).lowercased()
            let valueRange = match.range(at: 2).location != NSNotFound ? match.range(at: 2) : match.range(at: 3)
            let value = ns.substring(with: valueRange)
            result[key] = NovelTextUtilities.decodeHTMLEntities(value)
        }
        return result
    }
}