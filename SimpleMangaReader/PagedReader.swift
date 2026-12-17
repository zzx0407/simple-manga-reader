import SwiftUI
import UIKit

enum PageSource: Sendable {
    case images([URL])
    case pdf(PDFDocumentHandle)

    var pageCount: Int {
        switch self {
        case .images(let urls):
            return urls.count
        case .pdf(let handle):
            return handle.pageCount
        }
    }
}

/// 日式漫画阅读器：从右到左翻页。
/// 下一页在当前页左侧，手指向右滑动（或点左侧箭头）进入下一页；
/// 手指向左滑动（或点右侧箭头）返回上一页。
struct PagedReader: View {
    let source: PageSource
    let documentKey: String

    @EnvironmentObject private var settings: ReaderSettings
    @EnvironmentObject private var history: ReadingHistoryStore

    @State private var index: Int
    @State private var images: [Int: UIImage] = [:]
    @State private var loadingPages: Set<Int> = []
    @State private var renderVersion = 0

    init(source: PageSource, documentKey: String, initialIndex: Int = 0) {
        self.source = source
        self.documentKey = documentKey
        let upper = max(source.pageCount - 1, 0)
        _index = State(initialValue: min(max(initialIndex, 0), upper))
    }

    private struct SettingsKey: Equatable {
        let autoCrop: Bool
        let smoothing: Bool
    }

    private var settingsKey: SettingsKey {
        SettingsKey(autoCrop: settings.autoCropEnabled, smoothing: settings.smoothingEnabled)
    }

    var body: some View {
        ZStack {
            GeometryReader { geometry in
                MangaPagingView(
                    pageCount: source.pageCount,
                    size: geometry.size,
                    images: images,
                    index: $index,
                    onRequestAround: { center in
                        loadAround(center: center)
                    }
                )
            }
            .ignoresSafeArea()

            VStack {
                Spacer()
                controls
            }
        }
        .background(Color.black)
        .task(id: settingsKey) {
            await prepareForDisplay()
        }
        .onChange(of: index) { _, newValue in
            history.update(key: documentKey, index: newValue, total: source.pageCount)
            loadAround(center: newValue)
        }
    }

    private var controls: some View {
        HStack(spacing: 20) {
            Button {
                goTo(index + 1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.title3.weight(.semibold))
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .disabled(index >= source.pageCount - 1)
            .accessibilityLabel("下一页")

            Text("\(index + 1) / \(source.pageCount)")
                .font(.subheadline.monospacedDigit())

            Button {
                goTo(index - 1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.title3.weight(.semibold))
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .disabled(index == 0)
            .accessibilityLabel("上一页")
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(.black.opacity(0.55), in: Capsule())
        .padding(.bottom, 12)
    }

    private func goTo(_ newIndex: Int) {
        guard newIndex >= 0, newIndex < source.pageCount, newIndex != index else { return }
        ensureLoaded(newIndex)
        ensureLoaded(newIndex + (newIndex > index ? 1 : -1))
        index = newIndex
    }

    // MARK: - 加载与预取

    @MainActor
    private func prepareForDisplay() async {
        renderVersion += 1
        images = [:]
        loadingPages = []
        history.update(key: documentKey, index: index, total: source.pageCount)
        loadAround(center: index)
    }

    private func loadAround(center: Int) {
        let clamped = min(max(center, 0), max(source.pageCount - 1, 0))
        ensureLoaded(clamped)
        ensureLoaded(clamped + 1)
        ensureLoaded(clamped - 1)
        let kept = (clamped - 2)...(clamped + 2)
        for key in Array(images.keys) where !kept.contains(key) {
            images.removeValue(forKey: key)
        }
    }

    private func ensureLoaded(_ pageIndex: Int) {
        guard pageIndex >= 0, pageIndex < source.pageCount else { return }
        guard images[pageIndex] == nil, !loadingPages.contains(pageIndex) else { return }
        loadingPages.insert(pageIndex)

        let version = renderVersion
        let currentSource = source
        let autoCrop = settings.autoCropEnabled
        let smoothing = settings.smoothingEnabled
        // 屏幕的物理像素尺寸，用来把页面缩到刚好铺满屏幕
        let bounds = UIScreen.main.bounds
        let screenScale = UIScreen.main.scale
        let viewport = CGSize(width: bounds.width * screenScale, height: bounds.height * screenScale)

        Task {
            let loaded = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                PageRenderer.render(
                    source: currentSource,
                    index: pageIndex,
                    autoCrop: autoCrop,
                    smoothing: smoothing,
                    viewport: viewport
                )
            }.value
            guard renderVersion == version else { return }
            loadingPages.remove(pageIndex)
            if let loaded {
                images[pageIndex] = loaded
            }
        }
    }
}
