import Foundation
import UIKit
import Combine
import ZIPFoundation

@MainActor
final class EpubReaderModel: ObservableObject {
    enum Phase {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    @Published var phase: Phase = .idle
    @Published var pageURLs: [URL] = []

    private var tempDir: URL?

    func load(epubURL: URL) {
        guard case .idle = phase else { return }
        phase = .loading

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("epub-\(UUID().uuidString)", isDirectory: true)
        tempDir = dir

        Task.detached(priority: .userInitiated) {
            do {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try FileManager.default.unzipItem(at: epubURL, to: dir)
                let pages = Self.collectPages(epubURL: epubURL, extractedDir: dir)
                await MainActor.run {
                    self.pageURLs = pages
                    if pages.isEmpty {
                        self.phase = .failed("这个 EPUB 里没有找到漫画图片（可能不是图片型 EPUB 或带 DRM）")
                    } else {
                        self.phase = .loaded
                    }
                }
            } catch {
                await MainActor.run {
                    self.phase = .failed(error.localizedDescription)
                }
            }
        }
    }

    func cleanup() {
        guard let dir = tempDir else { return }
        try? FileManager.default.removeItem(at: dir)
        tempDir = nil
    }

    nonisolated private static func collectPages(epubURL: URL, extractedDir: URL) -> [URL] {
        if let archive = Archive(url: epubURL, accessMode: .read) {
            let entries = Array(archive)
            if let info = EpubParser.parse(archive: archive, entries: entries) {
                let urls = info.pagePaths
                    .map { extractedDir.appendingPathComponent($0) }
                    .filter { FileManager.default.fileExists(atPath: $0.path) }
                if !urls.isEmpty {
                    return urls
                }
            }
        }
        // 保底：按统一图片排序规则读取解压出来的图片
        return MangaFileOrder.collectImages(in: extractedDir)
    }
}