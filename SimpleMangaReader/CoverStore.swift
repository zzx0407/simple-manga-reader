import UIKit
import CoreGraphics
import ImageIO
import CryptoKit
import ZIPFoundation

/// 为文件夹列表生成并缓存 ZIP / PDF / EPUB / 图片文件夹的封面缩略图。
@MainActor
final class CoverStore: ObservableObject {
    @Published private var covers: [String: UIImage] = [:]

    private var loading: Set<String> = []
    private var failed: Set<String> = []
    /// 内存里最多保留多少张封面缩略图；超出后按加载先后淘汰，磁盘缓存仍然保留，滚回列表时会重新读盘。
    private let memoryLimit = 240
    private var loadedOrder: [String] = []
    private let cacheDirectory: URL

    init() {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        cacheDirectory = base.appendingPathComponent("SimpleMangaReaderCovers", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
    }

    func image(for url: URL) -> UIImage? {
        covers[url.standardizedFileURL.path]
    }

    func loadCover(for url: URL) {
        let key = url.standardizedFileURL.path
        if covers[key] != nil || loading.contains(key) || failed.contains(key) { return }
        loading.insert(key)

        let cacheURL = cacheDirectory.appendingPathComponent(Self.cacheFileName(for: key))
        Task {
            let generated = await Task.detached(priority: .utility) { () -> UIImage? in
                if let cached = UIImage(contentsOfFile: cacheURL.path) {
                    return cached
                }
                let image = Self.makeCover(for: url)
                if let image, let data = image.jpegData(compressionQuality: 0.82) {
                    try? data.write(to: cacheURL, options: .atomic)
                }
                return image
            }.value

            loading.remove(key)
            if let generated {
                store(generated, for: key)
            } else {
                failed.insert(key)
            }
        }
    }

    private func store(_ image: UIImage, for key: String) {
        covers[key] = image
        loadedOrder.removeAll { $0 == key }
        loadedOrder.append(key)
        while loadedOrder.count > memoryLimit {
            let evicted = loadedOrder.removeFirst()
            covers.removeValue(forKey: evicted)
        }
    }

    nonisolated private static func cacheFileName(for key: String) -> String {
        let digest = SHA256.hash(data: Data(key.utf8))
        return digest.map { String(format: "%02x", $0) }.joined() + ".jpg"
    }

    nonisolated private static func makeCover(for url: URL) -> UIImage? {
        let ext = url.pathExtension.lowercased()
        if ext == "pdf" {
            guard let handle = PDFDocumentHandle(url: url) else { return nil }
            return PageRenderer.render(
                source: .pdf(handle),
                index: 0,
                autoCrop: false,
                smoothing: true,
                viewport: CGSize(width: 240, height: 320)
            )
        }
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
            guard let first = MangaFileOrder.collectImages(in: url).first else { return nil }
            // 直接让 ImageIO 按文件路径缩略解码，不必把整张原图读进内存
            return downsampledImage(at: first, maxPixel: 300)
        }
        if ext == "zip" || ext == "cbz" {
            return makeZipCover(from: url)
        }
        if ext == "epub" {
            return makeEpubCover(from: url)
        }
        return nil
    }

    nonisolated private static func makeZipCover(from url: URL) -> UIImage? {
        guard let archive = Archive(url: url, accessMode: .read) else { return nil }

        var candidates: [Entry] = []
        for entry in archive {
            guard entry.type == .file else { continue }
            let path = entry.path
            if MangaFileOrder.isJunk(relativePath: path) { continue }
            let ext = (path as NSString).pathExtension.lowercased()
            if MangaFileOrder.imageExtensions.contains(ext) {
                candidates.append(entry)
            }
        }
        guard let first = candidates.min(by: {
            MangaFileOrder.comparePaths($0.path, $1.path) == .orderedAscending
        }) else { return nil }

        var data = Data()
        do {
            _ = try archive.extract(first, skipCRC32: true) { chunk in
                data.append(chunk)
            }
        } catch {
            return nil
        }
        return downsampledImage(from: data, maxPixel: 300)
    }

    nonisolated private static func makeEpubCover(from url: URL) -> UIImage? {
        guard let archive = Archive(url: url, accessMode: .read) else { return nil }
        // 优先读取 OPF 中标记的 cover-image；找不到时退回第一张图片
        var entries: [Entry] = []
        for entry in archive {
            guard entry.type == .file else { continue }
            if MangaFileOrder.isJunk(relativePath: entry.path) { continue }
            entries.append(entry)
        }
        if let coverEntry = EpubParser.coverEntry(in: archive, entries: entries),
           let data = extractData(archive: archive, entry: coverEntry),
           let image = downsampledImage(from: data, maxPixel: 300) {
            return image
        }
        let imageEntries: [Entry] = entries.filter { entry in
            let ext = (entry.path as NSString).pathExtension.lowercased()
            return MangaFileOrder.imageExtensions.contains(ext)
        }
        guard let first = imageEntries.min(by: { a, b in
            MangaFileOrder.comparePaths(a.path, b.path) == .orderedAscending
        }), let data = extractData(archive: archive, entry: first) else { return nil }
        return downsampledImage(from: data, maxPixel: 300)
    }

    nonisolated static func extractData(archive: Archive, entry: Entry, maxBytes: Int = 20_000_000) -> Data? {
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

    nonisolated private static func downsampledImage(at url: URL, maxPixel: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return downsampledImage(from: source, maxPixel: maxPixel)
    }

    nonisolated private static func downsampledImage(from data: Data, maxPixel: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return downsampledImage(from: source, maxPixel: maxPixel)
    }

    nonisolated private static func downsampledImage(from source: CGImageSource, maxPixel: Int) -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }
}
