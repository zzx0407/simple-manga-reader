import SwiftUI

struct ZipReaderView: View {
    let zipURL: URL
    let startFromBeginning: Bool
    let onReachEnd: (() -> Void)?

    @StateObject private var model = ZipReaderModel()
    @EnvironmentObject private var history: ReadingHistoryStore

    init(
        zipURL: URL,
        startFromBeginning: Bool = false,
        onReachEnd: (() -> Void)? = nil
    ) {
        self.zipURL = zipURL
        self.startFromBeginning = startFromBeginning
        self.onReachEnd = onReachEnd
    }

    var body: some View {
        Group {
            switch model.phase {
            case .idle, .loading:
                VStack(spacing: 16) {
                    ProgressView()
                    Text("正在解压 \(zipURL.lastPathComponent)…")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }
            case .failed(let message):
                ContentUnavailableView(
                    "打不开这个 ZIP",
                    systemImage: "exclamationmark.triangle",
                    description: Text(message)
                )
            case .loaded:
                PagedReader(
                    source: .images(model.pageURLs),
                    documentKey: zipURL.standardizedFileURL.path,
                    initialIndex: startFromBeginning ? 0 : history.startIndex(for: zipURL),
                    onReachEnd: onReachEnd
                )
            }
        }
        .task(id: zipURL) {
            model.load(zipURL: zipURL)
        }
        .onDisappear {
            model.cleanup()
        }
    }
}