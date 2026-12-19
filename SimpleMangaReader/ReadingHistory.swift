import Foundation
import Combine

struct ReadingRecord: Codable, Equatable {
    var index: Int
    var total: Int
    var updatedAt: Date
    var markedRead: Bool

    init(index: Int, total: Int, updatedAt: Date, markedRead: Bool = false) {
        self.index = index
        self.total = total
        self.updatedAt = updatedAt
        self.markedRead = markedRead
    }

    private enum CodingKeys: String, CodingKey {
        case index, total, updatedAt, markedRead
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        index = try container.decode(Int.self, forKey: .index)
        total = try container.decode(Int.self, forKey: .total)
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date.distantPast
        markedRead = try container.decodeIfPresent(Bool.self, forKey: .markedRead) ?? false
    }

    var percent: Int {
        guard total > 0 else { return 0 }
        if markedRead { return 100 }
        let clamped = min(max(index, 0), total - 1)
        return Int((Double(clamped + 1) / Double(total) * 100.0).rounded())
    }
}

@MainActor
final class ReadingHistoryStore: ObservableObject {
    @Published private(set) var records: [String: ReadingRecord] = [:]

    private let defaults: UserDefaults
    private let storageKey = "SimpleMangaReader.readingHistory.v1"
    /// 翻页进度先在内存里合并，停顿一小会儿再整体落盘，避免每翻一页都同步编码整份记录。
    private var pendingPersist: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode([String: ReadingRecord].self, from: data) {
            records = decoded
        }
    }

    func key(for url: URL) -> String {
        url.standardizedFileURL.path
    }

    func record(for url: URL) -> ReadingRecord? {
        records[key(for: url)]
    }

    func record(forKey key: String) -> ReadingRecord? {
        records[key]
    }

    func isMarkedRead(_ url: URL) -> Bool {
        records[key(for: url)]?.markedRead ?? false
    }

    func isMarkedRead(key: String) -> Bool {
        records[key]?.markedRead ?? false
    }

    func startIndex(for url: URL) -> Int {
        guard let stored = record(for: url), stored.total > 0 else { return 0 }
        if stored.markedRead { return 0 }
        return min(max(stored.index, 0), stored.total - 1)
    }

    /// 上次读到的页索引（包含已标记已读的记录；用于“继续阅读”和回到上一卷）。
    func resumeIndex(for url: URL) -> Int? {
        guard let stored = record(for: url), stored.total > 0 else { return nil }
        return min(max(stored.index, 0), stored.total - 1)
    }

    func hasResumableProgress(for url: URL) -> Bool {
        guard let stored = record(for: url), stored.total > 0, !stored.markedRead else { return false }
        return stored.index > 0
    }

    func exportRecords() -> [String: ReadingRecord] {
        records
    }

    func replaceAll(_ newRecords: [String: ReadingRecord]) {
        cancelPendingPersist()
        records = newRecords
        persist()
    }

    func update(key: String, index: Int, total: Int) {
        guard total > 0 else { return }
        let clamped = min(max(index, 0), total - 1)
        if let existing = records[key],
           !existing.markedRead,
           existing.index == clamped,
           existing.total == total {
            return
        }
        records[key] = ReadingRecord(index: clamped, total: total, updatedAt: Date(), markedRead: false)
        schedulePersist()
    }

    func markRead(url: URL, totalPages: Int? = nil) {
        let key = key(for: url)
        let existing = records[key]
        let total = max(totalPages ?? existing?.total ?? 1, 1)
        records[key] = ReadingRecord(
            index: max(total - 1, 0),
            total: total,
            updatedAt: Date(),
            markedRead: true
        )
        cancelPendingPersist()
        persist()
    }

    func unmarkRead(url: URL) {
        let key = key(for: url)
        guard records[key] != nil else { return }
        records.removeValue(forKey: key)
        cancelPendingPersist()
        persist()
    }

    /// 立即把还没落盘的进度写进 UserDefaults（App 退到后台时调用，避免丢掉最后一次翻页）。
    func flush() {
        guard pendingPersist != nil else { return }
        cancelPendingPersist()
        persist()
    }

    private func cancelPendingPersist() {
        pendingPersist?.cancel()
        pendingPersist = nil
    }

    private func schedulePersist() {
        guard pendingPersist == nil else { return }
        pendingPersist = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled, let self else { return }
            self.pendingPersist = nil
            self.persist()
        }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(records) {
            defaults.set(data, forKey: storageKey)
        }
    }
}
