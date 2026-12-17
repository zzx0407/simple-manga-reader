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
    @State private var dragOffset: CGFloat = 0
    @State private var isAnimating = false
    @State private var renderVersion = 0
    @State private var viewWidth: CGFloat = 0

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
                pagerContent(size: geometry.size)
                    .onAppear {
                        viewWidth = geometry.size.width
                    }
                    .onChange(of: geometry.size.width) { _, newWidth in
                        viewWidth = newWidth
                    }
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
            loadAroundCurrent()
        }
    }

    // MARK: - 页面层

    private func pagerContent(size: CGSize) -> some View {
        ZStack {
            Color.black

            // 下一页放在左侧（日式从右到左）
            if index + 1 < source.pageCount {
                pageView(for: index + 1, size: size)
                    .offset(x: -size.width + dragOffset)
            }

            // 上一页放在右侧
            if index - 1 >= 0 {
                pageView(for: index - 1, size: size)
                    .offset(x: size.width + dragOffset)
            }

            pageView(for: index, size: size)
                .offset(x: dragOffset)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .contentShape(Rectangle())
        .gesture(dragGesture(width: size.width))
    }

    @ViewBuilder
    private func pageView(for pageIndex: Int, size: CGSize) -> some View {
        ZStack {
            Color.black
            if let image = images[pageIndex] {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            } else if pageIndex == index {
                ProgressView()
                    .tint(.white)
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private var controls: some View {
        HStack(spacing: 20) {
            Button {
                goTo(index + 1, width: viewWidth)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.title3.weight(.semibold))
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .disabled(index >= source.pageCount - 1 || isAnimating)
            .accessibilityLabel("下一页")

            Text("\(index + 1) / \(source.pageCount)")
                .font(.subheadline.monospacedDigit())

            Button {
                goTo(index - 1, width: viewWidth)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.title3.weight(.semibold))
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .disabled(index == 0 || isAnimating)
            .accessibilityLabel("上一页")
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(.black.opacity(0.55), in: Capsule())
        .padding(.bottom, 12)
    }

    // MARK: - 手势与翻页动画

    private func dragGesture(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .local)
            .onChanged { value in
                guard !isAnimating, width > 0 else { return }
                let dx = value.translation.width
                if dx > 0 {
                    if index + 1 < source.pageCount {
                        dragOffset = dx
                        ensureLoaded(index + 1)
                    } else {
                        dragOffset = dx * 0.22
                    }
                } else if dx < 0 {
                    if index > 0 {
                        dragOffset = dx
                        ensureLoaded(index - 1)
                    } else {
                        dragOffset = dx * 0.22
                    }
                }
            }
            .onEnded { value in
                guard !isAnimating, width > 0 else { return }
                let dx = value.translation.width
                let predicted = value.predictedEndTranslation.width
                let distanceThreshold = min(96, width * 0.25)
                let flickThreshold = width * 0.45

                var target: Int?
                if index + 1 < source.pageCount {
                    let distanceCommit = dx > distanceThreshold && predicted > -width * 0.05
                    let flickCommit = predicted > flickThreshold && dx > 12
                    if distanceCommit || flickCommit {
                        target = index + 1
                    }
                }
                if target == nil, index > 0 {
                    let distanceCommit = dx < -distanceThreshold && predicted < width * 0.05
                    let flickCommit = predicted < -flickThreshold && dx < -12
                    if distanceCommit || flickCommit {
                        target = index - 1
                    }
                }

                if let target {
                    goTo(target, width: width)
                } else {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.86)) {
                        dragOffset = 0
                    }
                }
            }
    }

    private func goTo(_ newIndex: Int, width: CGFloat) {
        guard !isAnimating,
              newIndex >= 0,
              newIndex < source.pageCount,
              newIndex != index,
              width > 0 else { return }
        isAnimating = true
        ensureLoaded(index)
        ensureLoaded(newIndex)
        ensureLoaded(newIndex + (newIndex > index ? 1 : -1))

        let version = renderVersion
        let targetOffset: CGFloat = newIndex > index ? width : -width
        withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
            dragOffset = targetOffset
        } completion: {
            guard renderVersion == version else { return }
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                index = newIndex
                dragOffset = 0
            }
            isAnimating = false
        }
    }

    // MARK: - 加载与预取

    @MainActor
    private func prepareForDisplay() async {
        renderVersion += 1
        images = [:]
        loadingPages = []
        isAnimating = false
        dragOffset = 0
        history.update(key: documentKey, index: index, total: source.pageCount)
        loadAroundCurrent()
    }

    private func loadAroundCurrent() {
        ensureLoaded(index)
        ensureLoaded(index + 1)
        ensureLoaded(index - 1)
        let kept = (index - 2)...(index + 2)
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
