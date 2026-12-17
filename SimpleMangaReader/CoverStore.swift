import UIKit
import CoreGraphics
import ImageIO
import CryptoKit
import ZIPFoundation

/// 为文件夹列表生成并缓存 ZIP / PDF 的封面缩略图。
@MainActor
final class CoverStore: ObservableObject {
    @Published private var covers: [String: UIImage] = [:]

    private var loading: Set<String> = []
    private var failed: Set<String> = []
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
                covers[key] = generated
            } else {
                failed.insert(key)
            }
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
        if ext == "zip" {
            return makeZipCover(from: url)
        }
        return nil
    }

    nonisolated private static func makeZipCover(from url: URL) -> UIImage? {
        let imageExts: Set<String> = [
            "jpg", "jpeg", "png", "webp", "gif", "bmp",
            "tif", "tiff", "heic", "heif", "avif"
        ]
        guard let archive = Archive(url: url, accessMode: .read) else { return nil }

        var candidates: [Entry] = []
        for entry in archive {
            guard entry.type == .file else { continue }
            let path = entry.path
            if path.hasPrefix("__MACOSX/") || path.contains("/__MACOSX/") { continue }
            let ext = (path as NSString).pathExtension.lowercased()
            if imageExts.contains(ext) {
                candidates.append(entry)
            }
        }
        guard let first = candidates.min(by: {
            $0.path.localizedStandardCompare($1.path) == .orderedAscending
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

    nonisolated private static func downsampledImage(from data: Data, maxPixel: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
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
