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
/// 底部进度条从右往左（第 1 页在最右），拖动时会显示目标页预览。
struct PagedReader: View {
    let source: PageSource
    let documentKey: String
    let onReachEnd: (() -> Void)?

    @EnvironmentObject private var settings: ReaderSettings
    @EnvironmentObject private var history: ReadingHistoryStore

    @State private var index: Int
    @State private var images: [Int: UIImage] = [:]
    @State private var loadingPages: Set<Int> = []
    @State private var renderVersion = 0
    @State private var isScrubbing = false
    @State private var scrubIndex = 0
    @State private var previewImage: UIImage?
    @State private var previewCache: [Int: UIImage] = [:]
    @State private var previewVersion = 0

    init(
        source: PageSource,
        documentKey: String,
        initialIndex: Int = 0,
        onReachEnd: (() -> Void)? = nil
    ) {
        self.source = source
        self.documentKey = documentKey
        self.onReachEnd = onReachEnd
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
                    },
                    onReachEnd: onReachEnd
                )
            }
            .ignoresSafeArea()

            if images[index] == nil {
                ProgressView()
                    .tint(.white)
            }

            VStack(spacing: 0) {
                Spacer()
                if isScrubbing {
                    previewCard
                        .padding(.bottom, 10)
                }
                bottomBar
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

    // MARK: - 拖动预览

    private var previewCard: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(0.08))
            if let previewImage {
                Image(uiImage: previewImage)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else {
                ProgressView()
                    .tint(.white)
            }
        }
        .frame(width: 132, height: 190)
        .overlay(alignment: .bottomTrailing) {
            Text("\(scrubIndex + 1)")
                .font(.caption2.monospacedDigit().weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(.black.opacity(0.72), in: Capsule())
                .padding(6)
        }
        .background(.black.opacity(0.4), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .shadow(color: .black.opacity(0.5), radius: 10, y: 4)
    }

    private func requestPreview(_ pageIndex: Int) {
        previewVersion += 1
        let version = previewVersion
        guard pageIndex >= 0, pageIndex < source.pageCount else {
            previewImage = nil
            return
        }
        if let full = images[pageIndex] {
            previewImage = full
            return
        }
        if let cached = previewCache[pageIndex] {
            previewImage = cached
            return
        }
        previewImage = nil

        let currentSource = source
        let autoCrop = settings.autoCropEnabled
        let smoothing = settings.smoothingEnabled
        let viewport = CGSize(width: 360, height: 520)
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
            guard previewVersion == version, isScrubbing, scrubIndex == pageIndex else { return }
            if let loaded {
                previewCache[pageIndex] = loaded
                if previewCache.count > 32 {
                    previewCache.removeAll()
                    previewCache[pageIndex] = loaded
                }
                previewImage = loaded
            }
        }
    }

    // MARK: - 底部进度条（从右往左）

    private var displayIndex: Int {
        isScrubbing ? scrubIndex : index
    }

    private var sliderBinding: Binding<Double> {
        Binding(
            get: { Double(isScrubbing ? scrubIndex : index) },
            set: { newValue in
                let upper = max(source.pageCount - 1, 0)
                let target = min(max(Int(newValue.rounded()), 0), upper)
                scrubIndex = target
                if isScrubbing {
                    requestPreview(target)
                } else {
                    jumpTo(target)
                }
            }
        )
    }

    private var bottomBar: some View {
        VStack(spacing: 6) {
            Text("\(displayIndex + 1) / \(source.pageCount)")
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.white)

            if source.pageCount > 1 {
                Slider(
                    value: sliderBinding,
                    in: 0...Double(source.pageCount - 1),
                    step: 1,
                    onEditingChanged: { editing in
                        if editing {
                            scrubIndex = index
                            isScrubbing = true
                            requestPreview(index)
                        } else {
                            previewVersion += 1
                            let upper = max(source.pageCount - 1, 0)
                            let target = min(max(scrubIndex, 0), upper)
                            isScrubbing = false
                            previewImage = nil
                            jumpTo(target)
                        }
                    }
                )
                .tint(.white)
                // 日漫从右往左：第 1 页在最右，越往左页数越大
                .rotationEffect(.degrees(180))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: 440)
        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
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
        previewVersion += 1
        previewCache = [:]
        previewImage = nil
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