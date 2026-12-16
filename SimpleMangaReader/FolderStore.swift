import Foundation
import Combine

@MainActor
final class FolderStore: ObservableObject {
    @Published var rootURL: URL?
    @Published var errorMessage: String?

    private let bookmarkKey = "SimpleMangaReader.rootBookmark"
    private var activeScopedURL: URL?

    init() {
        restoreBookmark()
    }

    func adopt(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        do {
            let data = try url.bookmarkData(
                options: .minimalBookmark,
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            if let old = activeScopedURL, old != url {
                old.stopAccessingSecurityScopedResource()
            }
            activeScopedURL = url
            UserDefaults.standard.set(data, forKey: bookmarkKey)
            rootURL = url
            errorMessage = nil
            _ = scoped
        } catch {
            if scoped {
                url.stopAccessingSecurityScopedResource()
            }
            errorMessage = "无法保存这个文件夹的访问权限：\(error.localizedDescription)"
        }
    }

    func forgetFolder() {
        activeScopedURL?.stopAccessingSecurityScopedResource()
        activeScopedURL = nil
        rootURL = nil
        UserDefaults.standard.removeObject(forKey: bookmarkKey)
    }

    private func restoreBookmark() {
        guard let data = UserDefaults.standard.data(forKey: bookmarkKey) else { return }
        var stale = false
        do {
            let url = try URL(
                resolvingBookmarkData: data,
                options: [.withoutUI],
                relativeTo: nil,
                bookmarkDataIsStale: &stale
            )
            _ = url.startAccessingSecurityScopedResource()
            activeScopedURL = url
            rootURL = url
            if stale, let newData = try? url.bookmarkData(
                options: .minimalBookmark,
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            ) {
                UserDefaults.standard.set(newData, forKey: bookmarkKey)
            }
        } catch {
            UserDefaults.standard.removeObject(forKey: bookmarkKey)
        }
    }
}