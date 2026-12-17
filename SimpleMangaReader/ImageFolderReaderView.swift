import SwiftUI

struct ImageFolderReaderView: View {
    let folderURL: URL
    let startAtSaved: Bool
    @Binding var controlsHidden: Bool
    let onReachStart: (() -> Void)?
    let onReachEnd: (() -> Void)?

    @StateObject private var model = ImageFolderReaderModel()
    @EnvironmentObject private var history: ReadingHistoryStore
    @EnvironmentObject private var settings: ReaderSettings

    init(
        folderURL: URL,
        startAtSaved: Bool = false,
        controlsHidden: Binding<Bool>,
        onReachStart: (() -> Void)? = nil,
        onReachEnd: (() -> Void)? = nil
    ) {
        self.folderURL = folderURL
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
                    Text("正在读取 \(folderURL.lastPathComponent)…")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }
            case .failed(let message):
                ContentUnavailableView(
                    "打不开这个图片文件夹",
                    systemImage: "exclamationmark.triangle",
                    description: Text(message)
                )
            case .loaded:
                let raw: PageSource = .images(model.pageURLs)
                let source = settings.showCoverPage ? raw : raw.withoutCover()
                PagedReader(
                    source: source,
                    documentKey: folderURL.standardizedFileURL.path,
                    initialIndex: startAtSaved ? (history.resumeIndex(for: folderURL) ?? 0) : 0,
                    controlsHidden: $controlsHidden,
                    onReachStart: onReachStart,
                    onReachEnd: onReachEnd
                )
                .id("\(folderURL.standardizedFileURL.path)-\(settings.showCoverPage)")
            }
        }
        .task(id: folderURL) {
            model.load(folderURL: folderURL)
        }
    }
}