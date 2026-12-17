import Foundation
import Combine

@MainActor
final class ImageFolderReaderModel: ObservableObject {
    enum Phase {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    @Published var phase: Phase = .idle
    @Published var pageURLs: [URL] = []

    func load(folderURL: URL) {
        guard case .idle = phase else { return }
        phase = .loading
        let dir = folderURL
        Task.detached(priority: .userInitiated) {
            let pages = MangaFileOrder.collectImages(in: dir)
            await MainActor.run {
                self.pageURLs = pages
                if pages.isEmpty {
                    self.phase = .failed("这个文件夹里没有找到图片")
                } else {
                    self.phase = .loaded
                }
            }
        }
    }

    func cleanup() {}
}