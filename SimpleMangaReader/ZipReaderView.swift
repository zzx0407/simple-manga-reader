import SwiftUI

struct ZipReaderView: View {
    let zipURL: URL
    @StateObject private var model = ZipReaderModel()
    @EnvironmentObject private var history: ReadingHistoryStore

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
                    initialIndex: history.startIndex(for: zipURL)
                )
            }
        }
        .navigationTitle(zipURL.deletingPathExtension().lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                SettingsButton()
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
