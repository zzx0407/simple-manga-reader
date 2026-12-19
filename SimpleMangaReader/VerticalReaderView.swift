import SwiftUI
import UIKit

/// 纵向连续滚动模式：像条漫/长图一样上下滑动。
struct VerticalReaderView: View {
    let source: PageSource
    let documentKey: String
    let initialPage: Int
    @Binding var controlsHidden: Bool
    let onSwitchToPaged: (Int) -> Void

    @EnvironmentObject private var settings: ReaderSettings
    @EnvironmentObject private var history: ReadingHistoryStore
    @EnvironmentObject private var bookmarks: BookmarkStore
    @ObservedObject private var night = NightReadingStore.shared

    @State private var currentPage: Int
    @State private var showBookmarks = false
    @State private var jumpTarget: Int?
    /// 拖动进度条期间只更新预览页码，松手后才真正跳转
    @State private var isScrubbing = false
    @State private var scrubPage = 0

    init(
        source: PageSource,
        documentKey: String,
        initialPage: Int,
        controlsHidden: Binding<Bool>,
        onSwitchToPaged: @escaping (Int) -> Void
    ) {
        self.source = source
        self.documentKey = documentKey
        let upper = max(source.pageCount - 1, 0)
        let clampedInitial = min(max(initialPage, 0), upper)
        self.initialPage = clampedInitial
        self._controlsHidden = controlsHidden
        self.onSwitchToPaged = onSwitchToPaged
        _currentPage = State(initialValue: clampedInitial)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if source.pageCount > 0 {
                VerticalScrollView(
                    source: source,
                    initialPage: initialPage,
                    currentPage: $currentPage,
                    jumpTarget: $jumpTarget,
                    autoCrop: settings.autoCropEnabled,
                    smoothing: settings.smoothingEnabled,
                    preloadPages: settings.preloadPages,
                    onTap: {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            controlsHidden.toggle()
                        }
                    }
                )
                .nightReadingFilter(night)
            } else {
                ContentUnavailableView(
                    "没有可显示的页面",
                    systemImage: "book",
                    description: Text("这个文件里没有找到图片")
                )
                .foregroundStyle(.white)
            }

            if !controlsHidden, source.pageCount > 0 {
                VStack {
                    Spacer()
                    bottomBar
                }
                .transition(.opacity)
            }
        }
        .background(Color.black)
        .onChange(of: currentPage) { _, newValue in
            history.update(key: documentKey, index: newValue, total: source.pageCount)
        }
        .sheet(isPresented: $showBookmarks) {
            BookmarksSheet(
                documentKey: documentKey,
                totalPages: source.pageCount,
                onSelect: { page in
                    let clamped = min(max(page, 0), max(source.pageCount - 1, 0))
                    currentPage = clamped
                    jumpTarget = clamped
                }
            )
        }
    }

    private var displayedPage: Int {
        isScrubbing ? scrubPage : currentPage
    }

    private var sliderBinding: Binding<Double> {
        Binding(
            get: { Double(displayedPage) },
            set: { newValue in
                scrubPage = min(max(Int(newValue.rounded()), 0), max(source.pageCount - 1, 0))
            }
        )
    }

    private var bottomBar: some View {
        VStack(spacing: 8) {
            if source.pageCount > 1 {
                Slider(
                    value: sliderBinding,
                    in: 0...Double(source.pageCount - 1),
                    step: 1,
                    onEditingChanged: { editing in
                        if editing {
                            scrubPage = currentPage
                            isScrubbing = true
                        } else {
                            isScrubbing = false
                            let target = min(max(scrubPage, 0), max(source.pageCount - 1, 0))
                            currentPage = target
                            jumpTarget = target
                        }
                    }
                )
                .tint(.white)
                .accessibilityLabel("跳转到指定页")
            }

            HStack(spacing: 16) {
                if settings.bookmarksEnabled {
                    Button {
                        bookmarks.toggle(key: documentKey, page: currentPage)
                    } label: {
                        Image(systemName: bookmarks.isBookmarked(key: documentKey, page: currentPage) ? "bookmark.fill" : "bookmark")
                            .foregroundStyle(bookmarks.isBookmarked(key: documentKey, page: currentPage) ? .orange : .white)
                    }
                    .accessibilityLabel("书签")
                }

                Text("\(displayedPage + 1) / \(source.pageCount)")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.white)

                if settings.bookmarksEnabled {
                    Button {
                        showBookmarks = true
                    } label: {
                        Image(systemName: "list.bullet")
                            .foregroundStyle(.white)
                    }
                    .accessibilityLabel("书签列表")
                }

                Button {
                    onSwitchToPaged(currentPage)
                } label: {
                    Label("翻页模式", systemImage: "book.pages")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.white)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .liquidGlass(cornerRadius: 28, variant: .clear, fallbackDark: true)
        .padding(.bottom, 16)
    }
}

private struct VerticalScrollView: UIViewRepresentable {
    let source: PageSource
    let initialPage: Int
    @Binding var currentPage: Int
    @Binding var jumpTarget: Int?
    let autoCrop: Bool
    let smoothing: Bool
    let preloadPages: Int
    let onTap: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> VerticalScrollContainer {
        let scrollView = VerticalScrollContainer()
        scrollView.backgroundColor = .black
        scrollView.showsVerticalScrollIndicator = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.alwaysBounceVertical = true
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.delegate = context.coordinator
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.numberOfTapsRequired = 1
        scrollView.addGestureRecognizer(tap)
        scrollView.onLayout = { [weak coordinator = context.coordinator] in
            coordinator?.handleLayout()
        }
        context.coordinator.attach(scrollView: scrollView)
        return scrollView
    }

    func updateUIView(_ uiView: VerticalScrollContainer, context: Context) {
        context.coordinator.update(parent: self)
    }

    static func dismantleUIView(_ uiView: VerticalScrollContainer, coordinator: Coordinator) {
        coordinator.teardown()
    }

    @MainActor
    final class Coordinator: NSObject, UIScrollViewDelegate {
        private var parent: VerticalScrollView
        private weak var scrollView: VerticalScrollContainer?

        private var pageViews: [Int: UIImageView] = [:]
        private var images: [Int: UIImage] = [:]
        private var pageHeights: [CGFloat] = []
        private var pageOrigins: [CGFloat] = []
        private var viewportWidth: CGFloat = 0
        private var viewportPixelSize: CGSize = .zero
        private var defaultHeight: CGFloat = 480

        private var lastRenderKey = ""
        private var didInitialScroll = false
        private var isProgrammaticScroll = false
        private var isScrollingDown = true
        private var lastOffsetY: CGFloat = 0
        private var currentCenterPage: Int = 0

        private var desiredPages: Set<Int> = []
        private var loadingPages: Set<Int> = []
        private var loadTask: Task<Void, Never>?
        private var generation = 0
        private var lastHandledJump: Int?

        init(parent: VerticalScrollView) {
            self.parent = parent
            self.currentCenterPage = parent.initialPage
        }

        func attach(scrollView: VerticalScrollContainer) {
            self.scrollView = scrollView
        }

        func update(parent: VerticalScrollView) {
            self.parent = parent
            syncLayoutIfNeeded()
        }

        func handleLayout() {
            syncLayoutIfNeeded()
        }

        func teardown() {
            generation += 1
            loadTask?.cancel()
            loadTask = nil
            loadingPages.removeAll()
            images.removeAll()
            pageViews.removeAll()
            pageHeights.removeAll()
            pageOrigins.removeAll()
        }

        private func syncLayoutIfNeeded() {
            guard let scrollView else { return }
            let width = scrollView.bounds.width
            guard width > 1 else { return }

            let scale = max(UIScreen.main.scale, 1)
            let screenSize = UIScreen.main.bounds.size
            let viewportHeight = max(scrollView.bounds.height, screenSize.height) * scale
            let newPixelSize = CGSize(width: max(width * scale, 1), height: max(viewportHeight, 1))
            let renderKey = "\(parent.autoCrop)-\(parent.smoothing)-\(Int(width.rounded()))-\(Int(scale))"

            if renderKey != lastRenderKey {
                lastRenderKey = renderKey
                viewportWidth = width
                viewportPixelSize = newPixelSize
                resetContent(scrollView: scrollView)
            } else if abs(newPixelSize.height - viewportPixelSize.height) > 1, parent.smoothing {
                // 顶栏显隐改变安全区高度时只更新参考视口，不重新排版、不清图片
                viewportPixelSize = newPixelSize
            }

            if !didInitialScroll {
                didInitialScroll = true
                let target = min(max(parent.currentPage, 0), max(pageHeights.count - 1, 0))
                scrollToPage(target, animated: false, updateBinding: false)
            }

            if let target = parent.jumpTarget, target != lastHandledJump {
                lastHandledJump = target
                let clamped = min(max(target, 0), max(pageHeights.count - 1, 0))
                scrollToPage(clamped, animated: true, updateBinding: true)
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    if self.parent.jumpTarget == target {
                        self.parent.jumpTarget = nil
                    }
                }
            }

            updateDesiredPages()
            loadNextIfNeeded()
        }

        private func resetContent(scrollView: VerticalScrollContainer) {
            generation += 1
            loadTask?.cancel()
            loadTask = nil
            loadingPages.removeAll()
            images.removeAll()
            desiredPages.removeAll()
            pageViews.values.forEach { $0.removeFromSuperview() }
            pageViews.removeAll()
            pageHeights.removeAll()
            pageOrigins.removeAll()
            lastOffsetY = 0
            isProgrammaticScroll = false
            didInitialScroll = false
            lastHandledJump = nil

            let count = parent.source.pageCount
            guard count > 0, viewportWidth > 1 else { return }

            defaultHeight = max(viewportWidth * 1.45, 1)
            pageHeights = Array(repeating: defaultHeight, count: count)
            pageOrigins = Array(repeating: 0, count: count)
            let placeholderColor = UIColor(white: 0.07, alpha: 1)
            for page in 0..<count {
                let imageView = UIImageView()
                imageView.backgroundColor = placeholderColor
                imageView.contentMode = .scaleAspectFit
                imageView.clipsToBounds = true
                scrollView.addSubview(imageView)
                pageViews[page] = imageView
            }
            scrollView.setContentOffset(.zero, animated: false)
            recomputeLayout(scrollView: scrollView)
        }

        private func recomputeLayout(scrollView: UIScrollView) {
            guard viewportWidth > 1, !pageHeights.isEmpty else { return }
            var y: CGFloat = 0
            for page in 0..<pageHeights.count {
                pageOrigins[page] = y
                let height = max(pageHeights[page], 1)
                pageViews[page]?.frame = CGRect(x: 0, y: y, width: viewportWidth, height: height)
                y += height
            }
            scrollView.contentSize = CGSize(width: viewportWidth, height: max(y, 1))
        }

        private func scrollToPage(_ page: Int, animated: Bool, updateBinding: Bool) {
            guard let scrollView, !pageOrigins.isEmpty else { return }
            let clamped = min(max(page, 0), pageOrigins.count - 1)
            let maxOffset = max(scrollView.contentSize.height - scrollView.bounds.height, 0)
            let targetY = min(max(pageOrigins[clamped], 0), maxOffset)
            let previous = currentCenterPage
            currentCenterPage = clamped
            isScrollingDown = clamped >= previous
            lastOffsetY = targetY
            if updateBinding, parent.currentPage != clamped {
                parent.currentPage = clamped
            }
            if animated {
                isProgrammaticScroll = true
                prioritize(around: clamped)
                scrollView.setContentOffset(CGPoint(x: 0, y: targetY), animated: true)
            } else {
                scrollView.setContentOffset(CGPoint(x: 0, y: targetY), animated: false)
            }
        }

        private func prioritize(around page: Int) {
            let count = pageHeights.count
            guard count > 0 else { return }
            let radius = max(2, min(parent.preloadPages, 5))
            let lo = max(0, page - radius)
            let hi = min(count - 1, page + radius)
            desiredPages = Set(lo...hi)
            currentCenterPage = min(max(page, 0), count - 1)
        }

        private func pageIndex(at y: CGFloat) -> Int {
            guard !pageOrigins.isEmpty else { return 0 }
            var low = 0
            var high = pageOrigins.count - 1
            var answer = 0
            while low <= high {
                let mid = (low + high) / 2
                if pageOrigins[mid] <= y {
                    answer = mid
                    low = mid + 1
                } else {
                    high = mid - 1
                }
            }
            return answer
        }

        private func updateDesiredPages() {
            guard let scrollView, !pageOrigins.isEmpty, scrollView.bounds.height > 1, scrollView.bounds.width > 1 else { return }
            let top = scrollView.contentOffset.y
            let height = scrollView.bounds.height
            let bottom = top + height
            let firstVisible = pageIndex(at: max(top, 0))
            let lastVisible = pageIndex(at: max(bottom - 1, top))
            let center = pageIndex(at: top + height / 2)

            currentCenterPage = center
            if !isProgrammaticScroll, parent.currentPage != center {
                parent.currentPage = center
            }

            let radius = max(2, min(parent.preloadPages, 5))
            let lo = max(0, firstVisible - radius)
            let hi = min(pageHeights.count - 1, lastVisible + radius)
            if lo <= hi {
                desiredPages = Set(lo...hi)
            }

            // 只保留当前窗口附近的图片，远离后释放内存（页高已记住，不会跳布局）
            let keepLo = max(0, lo - 2)
            let keepHi = min(pageHeights.count - 1, hi + 2)
            for page in Array(images.keys) where page < keepLo || page > keepHi {
                images.removeValue(forKey: page)
                pageViews[page]?.image = nil
            }
        }

        private func loadPriority(_ page: Int) -> (Int, Int) {
            let current = currentCenterPage
            if page == current { return (0, 0) }
            let distance = abs(page - current)
            if isScrollingDown {
                return page > current ? (1, distance) : (2, distance)
            }
            return page < current ? (1, distance) : (2, distance)
        }

        private func loadNextIfNeeded() {
            guard loadTask == nil, scrollView != nil, !pageOrigins.isEmpty, viewportPixelSize.width > 1 else { return }
            let candidates = desiredPages.filter { images[$0] == nil && !loadingPages.contains($0) }
            guard let next = candidates.min(by: { loadPriority($0) < loadPriority($1) }) else { return }
            loadingPages.insert(next)

            let gen = generation
            let source = parent.source
            let autoCrop = parent.autoCrop
            let smoothing = parent.smoothing
            let viewport = viewportPixelSize
            let priority: TaskPriority = next == currentCenterPage ? .userInitiated : .utility

            loadTask = Task { [weak self] in
                let loaded = await Task.detached(priority: priority) { () -> UIImage? in
                    PageRenderer.render(
                        source: source,
                        index: next,
                        autoCrop: autoCrop,
                        smoothing: smoothing,
                        viewport: viewport
                    )
                }.value
                guard let self, self.generation == gen else { return }
                self.loadingPages.remove(next)
                self.loadTask = nil
                if let loaded {
                    self.applyImage(loaded, page: next)
                }
                if self.generation == gen {
                    self.updateDesiredPages()
                    self.loadNextIfNeeded()
                }
            }
        }

        private func applyImage(_ image: UIImage, page: Int) {
            guard let scrollView, page >= 0, page < pageHeights.count, viewportWidth > 1 else { return }
            images[page] = image
            pageViews[page]?.image = image

            let ratio = max(image.size.width, 1) > 0 ? image.size.height / max(image.size.width, 1) : 1.45
            let newHeight = max(viewportWidth * ratio, 1)
            let oldHeight = pageHeights[page]
            let delta = newHeight - oldHeight
            guard abs(delta) > 0.25 else { return }

            let oldOrigin = pageOrigins[page]
            let oldBottom = oldOrigin + oldHeight
            let offsetY = scrollView.contentOffset.y
            pageHeights[page] = newHeight
            recomputeLayout(scrollView: scrollView)

            // 正在加载的页如果在当前视口上方，高度变化时补偿偏移，保证屏幕里的内容不跳动
            if oldBottom <= offsetY + 0.5, !isProgrammaticScroll {
                let maxOffset = max(scrollView.contentSize.height - scrollView.bounds.height, 0)
                let adjusted = min(max(offsetY + delta, 0), maxOffset)
                scrollView.setContentOffset(CGPoint(x: 0, y: adjusted), animated: false)
                lastOffsetY = adjusted
            }
        }

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            parent.onTap()
        }

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            isProgrammaticScroll = false
            // 手动滚动之后允许再次跳到同一个目标页
            lastHandledJump = nil
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard !isProgrammaticScroll else { return }
            let y = scrollView.contentOffset.y
            if abs(y - lastOffsetY) > 0.5 {
                isScrollingDown = y > lastOffsetY
                lastOffsetY = y
            }
            updateDesiredPages()
            loadNextIfNeeded()
        }

        func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
            isProgrammaticScroll = false
            updateDesiredPages()
            loadNextIfNeeded()
        }

        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
            updateDesiredPages()
            loadNextIfNeeded()
        }
    }
}

private final class VerticalScrollContainer: UIScrollView {
    var onLayout: (() -> Void)?

    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?()
    }
}
