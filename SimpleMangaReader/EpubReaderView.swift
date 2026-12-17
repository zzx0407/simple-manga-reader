import SwiftUI

struct EpubReaderView: View {
    let epubURL: URL
    let startAtSaved: Bool
    @Binding var controlsHidden: Bool
    let onReachStart: (() -> Void)?
    let onReachEnd: (() -> Void)?

    @StateObject private var model = EpubReaderModel()
    @EnvironmentObject private var history: ReadingHistoryStore
    @EnvironmentObject private var settings: ReaderSettings

    init(
        epubURL: URL,
        startAtSaved: Bool = false,
        controlsHidden: Binding<Bool>,
        onReachStart: (() -> Void)? = nil,
        onReachEnd: (() -> Void)? = nil
    ) {
        self.epubURL = epubURL
        self.startAtSaved = startAtSaved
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
                    Text("正在打开 \(epubURL.lastPathComponent)…")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }
            case .failed(let message):
                ContentUnavailableView(
                    "打不开这个 EPUB",
                    systemImage: "exclamationmark.triangle",
                    description: Text(message)
                )
            case .loaded:
                let raw: PageSource = .images(model.pageURLs)
                let source = settings.showCoverPage ? raw : raw.withoutCover()
                PagedReader(
                    source: source,
                    documentKey: epubURL.standardizedFileURL.path,
                    initialIndex: startAtSaved ? (history.resumeIndex(for: epubURL) ?? 0) : 0,
                    controlsHidden: $controlsHidden,
                    onReachStart: onReachStart,
                    onReachEnd: onReachEnd
                )
                .id("\(epubURL.standardizedFileURL.path)-\(settings.showCoverPage)")
            }
        }
        .task(id: epubURL) {
            model.load(epubURL: epubURL)
        }
        .onDisappear {
            model.cleanup()
        }
    }
}