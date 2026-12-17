import Foundation
import UIKit
import Combine
import ZIPFoundation

@MainActor
final class ZipReaderModel: ObservableObject {
    enum Phase {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    @Published var phase: Phase = .idle
    @Published var pageURLs: [URL] = []

    private var tempDir: URL?

    func load(zipURL: URL, preloadURL: URL? = nil) {
        guard case .idle = phase else { return }

        // 如果上一卷已经把这一卷提前解压好了，直接用
        if let pkg = MangaPreloadCache.shared.take(for: zipURL) {
            tempDir = pkg.dir
            pageURLs = pkg.pages
            phase = .loaded
            startPreloadIfNeeded(preloadURL)
            return
        }

        phase = .loading

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("manga-\(UUID().uuidString)", isDirectory: true)
        tempDir = dir

        Task.detached(priority: .userInitiated) {
            do {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try FileManager.default.unzipItem(at: zipURL, to: dir)
                let pages = MangaFileOrder.collectImages(in: dir)
                await MainActor.run {
                    self.pageURLs = pages
                    if pages.isEmpty {
                        self.phase = .failed("这个 ZIP 里没有找到图片")
                    } else {
                        self.phase = .loaded
                        self.startPreloadIfNeeded(preloadURL)
                    }
                }
            } catch {
                await MainActor.run {
                    self.phase = .failed(error.localizedDescription)
                }
            }
        }
    }

    private func startPreloadIfNeeded(_ url: URL?) {
        guard let url else { return }
        let ext = url.pathExtension.lowercased()
        guard ext == "zip" || ext == "cbz" else { return }
        guard MangaPreloadCache.shared.beginPreload(for: url) else { return }
        Task.detached(priority: .utility) {
            let dir = FileManager.default.temporaryDirectory
                .appendingPathComponent("manga-preload-\(UUID().uuidString)", isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try FileManager.default.unzipItem(at: url, to: dir)
                let pages = MangaFileOrder.collectImages(in: dir)
                if pages.isEmpty {
                    try? FileManager.default.removeItem(at: dir)
                    MangaPreloadCache.shared.cancelPreload(for: url)
                } else {
                    MangaPreloadCache.shared.finishPreload(
                        for: url,
                        package: MangaPreloadCache.Package(dir: dir, pages: pages)
                    )
                }
            } catch {
                try? FileManager.default.removeItem(at: dir)
                MangaPreloadCache.shared.cancelPreload(for: url)
            }
        }
    }

    func cleanup() {
        guard let dir = tempDir else { return }
        try? FileManager.default.removeItem(at: dir)
        tempDir = nil
    }

    nonisolated static func collectImages(in dir: URL) -> [URL] {
        MangaFileOrder.collectImages(in: dir)
    }
}