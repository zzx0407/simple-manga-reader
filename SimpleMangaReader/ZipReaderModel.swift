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

    func load(zipURL: URL) {
        guard case .idle = phase else { return }
        phase = .loading

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("manga-\(UUID().uuidString)", isDirectory: true)
        tempDir = dir

        Task.detached(priority: .userInitiated) {
            do {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try FileManager.default.unzipItem(at: zipURL, to: dir)
                let pages = Self.collectImages(in: dir)
                await MainActor.run {
                    self.pageURLs = pages
                    if pages.isEmpty {
                        self.phase = .failed("这个 ZIP 里没有找到图片")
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

    nonisolated private static func collectImages(in dir: URL) -> [URL] {
        let exts: Set<String> = [
            "jpg", "jpeg", "png", "webp", "gif", "bmp",
            "tif", "tiff", "heic", "heif", "avif"
        ]
        guard let enumerator = FileManager.default.enumerator(
            at: dir,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        var urls: [URL] = []
        for case let fileURL as URL in enumerator {
            if fileURL.path.contains("/__MACOSX/") { continue }
            if exts.contains(fileURL.pathExtension.lowercased()) {
                urls.append(fileURL)
            }
        }
        return urls.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }
}