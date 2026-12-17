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
/// 下一页在当前页左侧，手指向右滑动进入下一页；向左滑动返回上一页。
/// 底部是从右到左的进度条，拖动时显示目标页预览。
struct PagedReader: View {
    let source: PageSource
    let documentKey: String

    @EnvironmentObject private var settings: ReaderSettings
    @EnvironmentObject private var history: ReadingHistoryStore

    @State private var index: Int
    @State private var images: [Int: UIImage] = [:]
    @State private var loadingPages: Set<Int> = []
    @State private var renderVersion = 0
    @State private var isScrubbing = false
    @State private var scrubIndex = 0
    @State private var previewImage: UIImage?
    @State private var previewForIndex = -1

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

            if images[index] == nil {
                ProgressView()
                    .tint(.white)
            }

            if isScrubbing {
                scrubPreview
                    .task(id: scrubIndex) {
                        await loadScrubPreview(for: scrubIndex)
                    }
            }

            VStack {
                Spacer()
                bottomBar
            }
        }
        .background(Color.black)
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .task(id: settingsKey) {
            await prepareForDisplay()
        }
        .onChange(of: index) { _, newValue in
            history.update(key: documentKey, index: newValue, total: source.pageCount)
            loadAround(center: newValue)
        }
    }

    // MARK: - 底部进度条与拖动预览

    private var displayIndex: Int {
        isScrubbing ? scrubIndex : index
    }

    private var scrubPreviewImage: UIImage? {
        if let cached = images[scrubIndex] {
            return cached
        }
        if previewForIndex == scrubIndex {
            return previewImage
        }
        return nil
    }

    private var scrubPreview: some View {
        ZStack {
            Color.black

            if let image = scrubPreviewImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                ProgressView()
                    .tint(.white)
            }
        }
        .frame(width: 230, height: 330)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.white.opacity(0.22), lineWidth: 1)
        )
        .overlay(alignment: .bottomTrailing) {
            Text("\(scrubIndex + 1)")
                .font(.caption.bold().monospacedDigit())
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.black.opacity(0.65), in: Capsule())
                .padding(8)
        }
        .shadow(color: Color.black.opacity(0.55), radius: 14, x: 0, y: 6)
    }

    private var bottomBar: some View {
        VStack(spacing: 6) {
            Text("\(displayIndex + 1) / \(source.pageCount)")
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.white)

            if source.pageCount > 1 {
                RTLPageSlider(
                    value: Double(displayIndex),
                    maxValue: Double(source.pageCount - 1),
                    onEditingChanged: { editing in
                        if editing {
                            beginScrub()
                        } else {
                            endScrub()
                        }
                    },
                    onChange: { newValue in
                        updateScrub(newValue)
                    }
                )
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: 440)
        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }

    private func beginScrub() {
        scrubIndex = index
        previewImage = nil
        previewForIndex = -1
        isScrubbing = true
    }

    private func updateScrub(_ rawValue: Double) {
        let upper = max(source.pageCount - 1, 0)
        let target = min(max(Int(rawValue.rounded()), 0), upper)
        if !isScrubbing {
            isScrubbing = true
        }
        if scrubIndex != target {
            scrubIndex = target
        }
    }

    private func endScrub() {
        let upper = max(source.pageCount - 1, 0)
        let target = min(max(scrubIndex, 0), upper)
        isScrubbing = false
        previewImage = nil
        previewForIndex = -1
        jumpTo(target)
    }

    @MainActor
    private func loadScrubPreview(for pageIndex: Int) async {
        guard pageIndex >= 0, pageIndex < source.pageCount else { return }
        if let cached = images[pageIndex] {
            previewImage = cached
            previewForIndex = pageIndex
            return
        }
        if previewForIndex == pageIndex, previewImage != nil {
            return
        }

        // 快速拖动时先等一小会儿，避免为每个经过的页码都渲染预览
        try? await Task.sleep(nanoseconds: 60_000_000)
        guard !Task.isCancelled else { return }

        let currentSource = source
        let autoCrop = settings.autoCropEnabled
        let viewport = CGSize(width: 720, height: 960)
        let loaded = await Task.detached(priority: .userInitiated) { () -> UIImage? in
            PageRenderer.render(
                source: currentSource,
                index: pageIndex,
                autoCrop: autoCrop,
                smoothing: false,
                viewport: viewport
            )
        }.value

        guard !Task.isCancelled else { return }
        previewImage = loaded
        previewForIndex = pageIndex
    }

    private func jumpTo(_ newIndex: Int) {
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
        if !history.isMarkedRead(key: documentKey) {
            history.update(key: documentKey, index: index, total: source.pageCount)
        }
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