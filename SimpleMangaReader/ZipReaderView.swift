import SwiftUI

struct ZipReaderView: View {
    let zipURL: URL
    let startAtSaved: Bool
    let preloadURL: URL?
    @Binding var controlsHidden: Bool
    let onReachStart: (() -> Void)?
    let onReachEnd: (() -> Void)?

    @StateObject private var model = ZipReaderModel()
    @EnvironmentObject private var history: ReadingHistoryStore
    @EnvironmentObject private var settings: ReaderSettings

    init(
        zipURL: URL,
        startAtSaved: Bool = false,
        preloadURL: URL? = nil,
        controlsHidden: Binding<Bool>,
        onReachStart: (() -> Void)? = nil,
        onReachEnd: (() -> Void)? = nil
    ) {
        self.zipURL = zipURL
        self.startAtSaved = startAtSaved
        self.preloadURL = preloadURL
        self._controlsHidden = controlsHidden
        self.onReachStart = onReachStart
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
                let raw: PageSource = .images(model.pageURLs)
                let source = settings.showCoverPage ? raw : raw.withoutCover()
                PagedReader(
                    source: source,
                    documentKey: zipURL.standardizedFileURL.path,
                    initialIndex: startAtSaved ? (history.resumeIndex(for: zipURL) ?? 0) : 0,
                    controlsHidden: $controlsHidden,
                    onReachStart: onReachStart,
                    onReachEnd: onReachEnd
                )
                .id("\(zipURL.standardizedFileURL.path)-\(settings.showCoverPage)")
            }
        }
        .task(id: zipURL) {
            model.load(zipURL: zipURL, preloadURL: preloadURL)
        }
        .onDisappear {
            model.cleanup()
        }
    }
}