import Foundation
import Combine

struct ReadingRecord: Codable, Equatable {
    var index: Int
    var total: Int
    var updatedAt: Date

    var percent: Int {
        guard total > 0 else { return 0 }
        let clamped = min(max(index, 0), total - 1)
        return Int((Double(clamped + 1) / Double(total) * 100.0).rounded())
    }
}

@MainActor
final class ReadingHistoryStore: ObservableObject {
    @Published private(set) var records: [String: ReadingRecord] = [:]

    private let defaults: UserDefaults
    private let storageKey = "SimpleMangaReader.readingHistory.v1"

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

    func startIndex(for url: URL) -> Int {
        guard let stored = record(for: url), stored.total > 0 else { return 0 }
        return min(max(stored.index, 0), stored.total - 1)
    }

    func update(key: String, index: Int, total: Int) {
        guard total > 0 else { return }
        let clamped = min(max(index, 0), total - 1)
        if let existing = records[key], existing.index == clamped, existing.total == total {
            return
        }
        records[key] = ReadingRecord(index: clamped, total: total, updatedAt: Date())
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(records) {
            defaults.set(data, forKey: storageKey)
        }
    }
}
