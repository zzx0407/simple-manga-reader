import Foundation

/// 提前在后台解压下一卷 ZIP，切换到下一卷时直接复用页列表。
final class MangaPreloadCache {
    struct Package {
        let dir: URL
        let pages: [URL]
    }

    static let shared = MangaPreloadCache()

    private let lock = NSLock()
    private var packages: [String: Package] = [:]
    private var inProgress: Set<String> = []

    private init() {}

    func key(for url: URL) -> String {
        url.standardizedFileURL.path
    }

    func beginPreload(for url: URL) -> Bool {
        let k = key(for: url)
        lock.lock()
        defer { lock.unlock() }
        if packages[k] != nil || inProgress.contains(k) {
            return false
        }
        inProgress.insert(k)
        return true
    }

    func finishPreload(for url: URL, package: Package) {
        let k = key(for: url)
        lock.lock()
        inProgress.remove(k)
        packages[k] = package
        lock.unlock()
    }

    func cancelPreload(for url: URL) {
        let k = key(for: url)
        lock.lock()
        inProgress.remove(k)
        lock.unlock()
    }

    func take(for url: URL) -> Package? {
        let k = key(for: url)
        lock.lock()
        defer { lock.unlock() }
        return packages.removeValue(forKey: k)
    }

    /// 退出阅读界面时清掉还没用上的预加载临时目录。
    func purgeAll() {
        lock.lock()
        let all = packages.values
        packages.removeAll()
        inProgress.removeAll()
        lock.unlock()
        for pkg in all {
            try? FileManager.default.removeItem(at: pkg.dir)
        }
    }
}