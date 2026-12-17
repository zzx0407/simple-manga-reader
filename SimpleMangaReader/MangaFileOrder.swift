import Foundation

/// 正文阅读和列表封面共用的图片收集/排序规则，避免两处不一致导致“列表有封面、打开却跳过封面”。
enum MangaFileOrder {
    static let imageExtensions: Set<String> = [
        "jpg", "jpeg", "png", "webp", "gif", "bmp",
        "tif", "tiff", "heic", "heif", "avif"
    ]

    static func isJunk(relativePath path: String) -> Bool {
        if path.hasPrefix("__MACOSX/") || path.contains("/__MACOSX/") { return true }
        let name = (path as NSString).lastPathComponent
        if name == ".DS_Store" || name.hasPrefix("._") { return true }
        return false
    }

    static func isHidden(relativePath path: String) -> Bool {
        path.split(separator: "/").contains { $0.hasPrefix(".") && $0 != "." && $0 != ".." }
    }

    /// 规则：隐藏路径（常是封面）优先，其余按 Finder 自然排序。
    static func comparePaths(_ a: String, _ b: String) -> ComparisonResult {
        let ah = isHidden(relativePath: a)
        let bh = isHidden(relativePath: b)
        if ah != bh {
            return ah ? .orderedAscending : .orderedDescending
        }
        return a.localizedStandardCompare(b)
    }

    static func sortedURLs(_ urls: [URL], relativeTo base: URL? = nil) -> [URL] {
        let basePath = base?.standardizedFileURL.path ?? ""
        return urls.sorted { lhs, rhs in
            let l = relativePath(lhs, basePath: basePath)
            let r = relativePath(rhs, basePath: basePath)
            return comparePaths(l, r) == .orderedAscending
        }
    }

    static func collectImages(in dir: URL) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(
            at: dir,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: []
        ) else { return [] }

        let basePath = dir.standardizedFileURL.path
        var urls: [URL] = []
        for case let fileURL as URL in enumerator {
            let rel = relativePath(fileURL, basePath: basePath)
            if isJunk(relativePath: rel) { continue }
            if imageExtensions.contains(fileURL.pathExtension.lowercased()) {
                urls.append(fileURL)
            }
        }
        return sortedURLs(urls, relativeTo: dir)
    }

    private static func relativePath(_ url: URL, basePath: String) -> String {
        let full = url.standardizedFileURL.path
        if !basePath.isEmpty, full.hasPrefix(basePath) {
            var rel = String(full.dropFirst(basePath.count))
            while rel.hasPrefix("/") { rel.removeFirst() }
            return rel
        }
        return full
    }
}