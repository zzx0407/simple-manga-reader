import SwiftUI
import CoreGraphics

/// 线程安全的 CGPDFDocument 包装，用于在后台线程渲染页面。
final class PDFDocumentHandle: @unchecked Sendable {
    let document: CGPDFDocument
    let pageOffset: Int

    init?(url: URL) {
        guard let document = CGPDFDocument(url as CFURL) else { return nil }
        self.document = document
        self.pageOffset = 0
    }

    init(document: CGPDFDocument, pageOffset: Int = 0) {
        self.document = document
        self.pageOffset = pageOffset
    }

    var pageCount: Int {
        max(document.numberOfPages - pageOffset, 0)
    }
}

struct PDFReaderView: View {
    let pdfURL: URL
    let startAtSaved: Bool
    @Binding var controlsHidden: Bool
    let onReachStart: (() -> Void)?
    let onReachEnd: (() -> Void)?

    @EnvironmentObject private var history: ReadingHistoryStore
    @EnvironmentObject private var settings: ReaderSettings
    @State private var handle: PDFDocumentHandle?
    @State private var failedMessage: String?

    init(
        pdfURL: URL,
        startAtSaved: Bool = false,
        controlsHidden: Binding<Bool>,
        onReachStart: (() -> Void)? = nil,
        onReachEnd: (() -> Void)? = nil
    ) {
        self.pdfURL = pdfURL
        self.startAtSaved = startAtSaved
        self._controlsHidden = controlsHidden
        self.onReachStart = onReachStart
        self.onReachEnd = onReachEnd
    }

    var body: some View {
        Group {
            if let handle {
                let raw: PageSource = .pdf(handle)
                let source = settings.showCoverPage ? raw : raw.withoutCover()
                if source.pageCount > 0 {
                    PagedReader(
                        source: source,
                        documentKey: pdfURL.standardizedFileURL.path,
                        initialIndex: startAtSaved ? (history.resumeIndex(for: pdfURL) ?? 0) : 0,
                        controlsHidden: $controlsHidden,
                        onReachStart: onReachStart,
                        onReachEnd: onReachEnd
                    )
                    .id("\(pdfURL.standardizedFileURL.path)-\(settings.showCoverPage)")
                } else {
                    ContentUnavailableView(
                        "没有可显示的页面",
                        systemImage: "doc",
                        description: Text("关闭“阅读时显示封面页”后没有剩余页面")
                    )
                }
            } else if let failedMessage {
                ContentUnavailableView(
                    "打不开这个 PDF",
                    systemImage: "exclamationmark.triangle",
                    description: Text(failedMessage)
                )
            } else {
                VStack(spacing: 16) {
                    ProgressView()
                    Text("正在打开 \(pdfURL.lastPathComponent)…")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }
            }
        }
        .task(id: pdfURL) {
            guard handle == nil, failedMessage == nil else { return }
            let url = pdfURL
            let opened = await Task.detached(priority: .userInitiated) {
                PDFDocumentHandle(url: url)
            }.value
            if let opened {
                if opened.pageCount > 0 {
                    handle = opened
                } else {
                    failedMessage = "这个 PDF 没有页面"
                }
            } else {
                failedMessage = "文件损坏或不是有效的 PDF"
            }
        }
    }
}