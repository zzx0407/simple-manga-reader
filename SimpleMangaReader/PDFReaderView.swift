import SwiftUI
import CoreGraphics

/// 线程安全的 CGPDFDocument 包装，用于在后台线程渲染页面。
final class PDFDocumentHandle: @unchecked Sendable {
    let document: CGPDFDocument

    init?(url: URL) {
        guard let document = CGPDFDocument(url as CFURL) else { return nil }
        self.document = document
    }

    var pageCount: Int {
        document.numberOfPages
    }
}

struct PDFReaderView: View {
    let pdfURL: URL
    let startFromBeginning: Bool
    let onReachEnd: (() -> Void)?

    @EnvironmentObject private var history: ReadingHistoryStore
    @State private var handle: PDFDocumentHandle?
    @State private var failedMessage: String?

    init(
        pdfURL: URL,
        startFromBeginning: Bool = false,
        onReachEnd: (() -> Void)? = nil
    ) {
        self.pdfURL = pdfURL
        self.startFromBeginning = startFromBeginning
        self.onReachEnd = onReachEnd
    }

    var body: some View {
        Group {
            if let handle {
                PagedReader(
                    source: .pdf(handle),
                    documentKey: pdfURL.standardizedFileURL.path,
                    initialIndex: startFromBeginning ? 0 : history.startIndex(for: pdfURL),
                    onReachEnd: onReachEnd
                )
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