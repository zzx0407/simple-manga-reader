import Foundation
import ZIPFoundation

/// 解析图片型 EPUB：按 OPF spine 顺序找到每页对应的图片，并识别封面。
enum EpubParser {
    struct Info {
        let coverPath: String?
        let pagePaths: [String]
    }

    private struct ManifestItem {
        let id: String
        let href: String
        let mediaType: String
        let properties: String
        let path: String
        var isImage: Bool {
            mediaType.lowercased().hasPrefix("image/") || isImageExtension(path)
        }
    }

    static func parse(archive: Archive, entries: [Entry]) -> Info? {
        let fileEntries = entries.filter { $0.type == .file }
        var entryByPath: [String: Entry] = [:]
        var entryByLowerPath: [String: Entry] = [:]
        for entry in fileEntries {
            let p = normalize(entry.path)
            entryByPath[p] = entry
            entryByLowerPath[p.lowercased()] = entry
        }

        func entry(for path: String) -> Entry? {
            entryByPath[path] ?? entryByLowerPath[path.lowercased()]
        }

        // 1. 找 container.xml → OPF 路径
        guard let containerEntry = fileEntries.first(where: { normalize($0.path).lowercased() == "meta-inf/container.xml" }),
              let containerData = extract(archive: archive, entry: containerEntry),
              let containerXML = String(data: containerData, encoding: .utf8) else {
            return nil
        }
        guard let fullPathRange = containerXML.range(of: "full-path\\s*=\\s*\"([^\"]+)\"", options: .regularExpression) else {
            return nil
        }
        let match = String(containerXML[fullPathRange])
        guard let valueStart = match.firstIndex(of: "\""),
              let valueEnd = match.lastIndex(of: "\""),
              valueStart < valueEnd else { return nil }
        let opfRaw = String(match[match.index(after: valueStart)..<valueEnd])
        let opfPath = normalize(opfRaw)
        guard let opfEntry = entry(for: opfPath),
              let opfData = extract(archive: archive, entry: opfEntry),
              let opfXML = String(data: opfData, encoding: .utf8) else {
            return nil
        }

        // 2. manifest
        var manifest: [String: ManifestItem] = [:]
        var manifestOrder: [ManifestItem] = []
        for tag in tags(in: opfXML, pattern: "<item\\b[^>]*>") {
            let attrs = attributes(in: tag)
            guard let id = attrs["id"], let href = attrs["href"] else { continue }
            let mediaType = attrs["media-type"] ?? ""
            let properties = attrs["properties"] ?? ""
            let path = resolve(href: href, relativeTo: opfPath)
            let item = ManifestItem(id: id, href: href, mediaType: mediaType, properties: properties, path: path)
            manifest[id] = item
            manifestOrder.append(item)
        }
        guard !manifest.isEmpty else { return nil }

        // 3. spine 顺序
        var spineItems: [ManifestItem] = []
        for tag in tags(in: opfXML, pattern: "<itemref\\b[^>]*>") {
            let attrs = attributes(in: tag)
            let idref = attrs["idref"] ?? attrs["id"] ?? ""
            if let item = manifest[idref] {
                spineItems.append(item)
            }
        }

        // 4. 封面
        var coverPath: String?
        if let coverItem = manifestOrder.first(where: { $0.properties.lowercased().contains("cover-image") }) {
            coverPath = coverItem.path
        } else {
            for tag in tags(in: opfXML, pattern: "<meta\\b[^>]*>") {
                let attrs = attributes(in: tag)
                if attrs["name"]?.lowercased() == "cover", let content = attrs["content"], let item = manifest[content] {
                    coverPath = item.path
                    break
                }
            }
        }
        if coverPath == nil {
            coverPath = manifestOrder.first(where: { $0.isImage })?.path
        }
        if let cp = coverPath, entry(for: cp) == nil {
            coverPath = nil
        }

        // 5. 按 spine 顺序收集图片（XHTML 页面解析其中的 img/image）
        var pagePaths: [String] = []
        var seen = Set<String>()
        func appendPage(_ path: String) {
            guard let _ = entry(for: path) else { return }
            guard !seen.contains(path.lowercased()) else { return }
            if pathHasImageExtension(path) {
                seen.insert(path.lowercased())
                pagePaths.append(path)
            }
        }

        // 封面优先放第 1 页
        if let coverPath {
            appendPage(coverPath)
        }

        for item in spineItems {
            if item.isImage {
                appendPage(item.path)
                continue
            }
            let lowerType = item.mediaType.lowercased()
            let ext = (item.path as NSString).pathExtension.lowercased()
            if lowerType.contains("html") || ext == "xhtml" || ext == "html" || ext == "htm" {
                guard let pageEntry = entry(for: item.path),
                      let data = extract(archive: archive, entry: pageEntry),
                      let xml = String(data: data, encoding: .utf8) else { continue }
                var refs: [String] = []
                for pattern in ["<img\\b[^>]*>", "<image\\b[^>]*>"] {
                    for tag in tags(in: xml, pattern: pattern) {
                        let attrs = attributes(in: tag)
                        if let src = attrs["src"] ?? attrs["xlink:href"] ?? attrs["href"] {
                            refs.append(src)
                        }
                    }
                }
                for ref in refs {
                    let resolved = resolve(href: ref, relativeTo: item.path)
                    appendPage(resolved)
                }
            }
        }

        // 6. 如果 spine 里一张图都没解析出来，退回按文件名排序全部图片
        if pagePaths.isEmpty {
            let allImages = fileEntries
                .filter { isImageExtension($0.path) }
                .sorted { MangaFileOrder.comparePaths($0.path, $1.path) == .orderedAscending }
            for entry in allImages {
                let p = normalize(entry.path)
                if !seen.contains(p.lowercased()) {
                    seen.insert(p.lowercased())
                    pagePaths.append(p)
                }
            }
        }

        return Info(coverPath: coverPath, pagePaths: pagePaths)
    }

    static func coverEntry(in archive: Archive, entries: [Entry]) -> Entry? {
        guard let info = parse(archive: archive, entries: entries), let coverPath = info.coverPath else {
            return nil
        }
        return entries.first { normalize($0.path) == coverPath }
    }

    // MARK: - Helpers

    static func extract(archive: Archive, entry: Entry, maxBytes: Int = 60_000_000) -> Data? {
        var data = Data()
        do {
            _ = try archive.extract(entry, skipCRC32: true) { chunk in
                if data.count < maxBytes {
                    data.append(chunk)
                }
            }
        } catch {
            return nil
        }
        return data.isEmpty ? nil : data
    }

    private static func isImageExtension(_ path: String) -> Bool {
        MangaFileOrder.imageExtensions.contains((path as NSString).pathExtension.lowercased())
    }

    private static func pathHasImageExtension(_ path: String) -> Bool {
        isImageExtension(path)
    }

    private static func normalize(_ path: String) -> String {
        let decoded = path.removingPercentEncoding ?? path
        var comps: [String] = []
        for comp in decoded.split(separator: "/") {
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

    private static func resolve(href: String, relativeTo baseFilePath: String) -> String {
        let decoded = href.removingPercentEncoding ?? href
        if decoded.hasPrefix("/") {
            return normalize(decoded)
        }
        let baseDir = (normalize(baseFilePath) as NSString).deletingLastPathComponent
        if baseDir.isEmpty {
            return normalize(decoded)
        }
        return normalize(baseDir + "/" + decoded)
    }

    private static func tags(in xml: String, pattern: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let ns = xml as NSString
        let range = NSRange(location: 0, length: ns.length)
        return regex.matches(in: xml, options: [], range: range).map { ns.substring(with: $0.range) }
    }

    private static func attributes(in tag: String) -> [String: String] {
        let pattern = "([A-Za-z_:][A-Za-z0-9_.:-]*)\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)')"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return [:] }
        let ns = tag as NSString
        let range = NSRange(location: 0, length: ns.length)
        var result: [String: String] = [:]
        for match in regex.matches(in: tag, options: [], range: range) {
            guard match.numberOfRanges >= 3 else { continue }
            let key = ns.substring(with: match.range(at: 1))
            let valueRange = match.range(at: 2).location != NSNotFound ? match.range(at: 2) : match.range(at: 3)
            let value = ns.substring(with: valueRange)
            result[key] = decodeEntities(value)
        }
        return result
    }

    private static func decodeEntities(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
    }
}