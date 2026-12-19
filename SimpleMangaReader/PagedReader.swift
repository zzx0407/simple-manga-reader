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
/// - 下一页在当前页左侧；支持点击区域、音量键、进度条实时跳页（拖动先低清、松手补高清）
/// - 支持双击/双指缩放、书签、纵向连续滚动、横屏手动双页拼页
/// - 支持在首尾页继续滑动无缝切到上一卷/下一卷
struct PagedReader: View {
    let source: PageSource
    let documentKey: String
    let onReachStart: (() -> Void)?
    let onReachEnd: (() -> Void)?

    @Binding var controlsHidden: Bool
    @EnvironmentObject private var settings: ReaderSettings
    @EnvironmentObject private var history: ReadingHistoryStore
    @EnvironmentObject private var bookmarks: BookmarkStore
    @ObservedObject private var night = NightReadingStore.shared
    @Environment(\.scenePhase) private var scenePhase

    // 当前显示槽位（单页模式下 1 槽 = 1 页；双页模式下 1 槽 = 1 个跨页）
    @State private var currentSlot: Int
    @State private var images: [Int: UIImage] = [:]
    @State private var fastImages: [Int: UIImage] = [:]
    @State private var loadingSlots: Set<Int> = []
    @State private var renderVersion = 0
    @State private var fastVersion = 0
    // 拖动进度条时的低清图渲染：同一时间只渲染一张，拖动中只保留最新目标
    @State private var fastRenderInFlight = false
    @State private var fastPendingSlot: Int?
    @State private var fastCacheOrder: [Int] = []
    @State private var fastActiveToken = 0
    // 进度条快滑用的全页小缩略图缓存（不参与 SwiftUI 状态更新）
    @State private var scrubThumbnails = ScrubThumbnailCache()
    @State private var thumbnailPrefetchTask: Task<Void, Never>?

    // 进度条拖动
    @State private var isScrubbing = false
    @State private var scrubSlot = 0

    // 界面/模式
    @State private var viewSize: CGSize
    @State private var isLandscape: Bool
    @State private var isVerticalMode = false
    @State private var isSpreadMode = false
    @State private var resumeBannerDismissed = false
    @State private var zoomRequest: ZoomRequest?
    @State private var showBookmarks = false

    @StateObject private var volumeKeys = VolumeKeyController()

    init(
        source: PageSource,
        documentKey: String,
        initialIndex: Int = 0,
        controlsHidden: Binding<Bool>,
        onReachStart: (() -> Void)? = nil,
        onReachEnd: (() -> Void)? = nil
    ) {
        self.source = source
        self.documentKey = documentKey
        self._controlsHidden = controlsHidden
        self.onReachStart = onReachStart
        self.onReachEnd = onReachEnd
        let upper = max(source.pageCount - 1, 0)
        let clamped = min(max(initialIndex, 0), upper)
        _currentSlot = State(initialValue: clamped)
        let screen = UIScreen.main.bounds.size
        _viewSize = State(initialValue: screen)
        _isLandscape = State(initialValue: screen.width > screen.height * 1.05)
    }

    // MARK: - 槽位映射（单页 / 双页拼页）

    private var effectiveSpread: Bool {
        isSpreadMode && isLandscape && settings.doublePageEnabled
    }

    private func makeSlots(spread: Bool) -> [[Int]] {
        let n = source.pageCount
        guard n > 0 else { return [] }
        if !spread {
            return (0..<n).map { [$0] }
        }
        // 日漫拼页：封面（第 0 页）单独一页，之后 (1,2)、(3,4)…
        var result: [[Int]] = [[0]]
        var p = 1
        while p < n {
            if p + 1 < n {
                result.append([p, p + 1])
            } else {
                result.append([p])
            }
            p += 2
        }
        return result
    }

    private var slots: [[Int]] {
        makeSlots(spread: effectiveSpread)
    }

    private var slotCount: Int {
        slots.count
    }

    private var currentSlotPages: [Int] {
        guard currentSlot >= 0, currentSlot < slots.count else { return [] }
        return slots[currentSlot]
    }

    /// 当前槽位对应的第一页（日漫拼页时是右侧那页）的原始页索引。
    private var primaryRawPage: Int {
        currentSlotPages.first ?? 0
    }

    private func slotIndex(forRaw raw: Int, in slotList: [[Int]]) -> Int {
        guard !slotList.isEmpty else { return 0 }
        if let idx = slotList.firstIndex(where: { $0.contains(raw) }) {
            return idx
        }
        return min(max(raw, 0), slotList.count - 1)
    }

    private var displayImages: [Int: UIImage] {
        var merged = fastImages
        for (k, v) in images {
            merged[k] = v
        }
        return merged
    }

    // MARK: - 设置变化 key

    private struct SettingsKey: Equatable {
        let autoCrop: Bool
        let smoothing: Bool
        let spread: Bool
        let width: Int
        let height: Int
    }

    private var settingsKey: SettingsKey {
        SettingsKey(
            autoCrop: settings.autoCropEnabled,
            smoothing: settings.smoothingEnabled,
            spread: effectiveSpread,
            width: Int(viewSize.width.rounded()),
            height: Int(viewSize.height.rounded())
        )
    }

    // MARK: - Body

    var body: some View {
        ZStack {
            if isVerticalMode {
                VerticalReaderView(
                    source: source,
                    documentKey: documentKey,
                    initialPage: primaryRawPage,
                    controlsHidden: $controlsHidden,
                    onSwitchToPaged: { page in
                        switchBackToPaged(rawPage: page)
                    }
                )
            } else {
                pagedContent
            }

            if let zoomRequest {
                ZoomOverlayView(request: zoomRequest) {
                    self.zoomRequest = nil
                }
                .id(zoomRequest.id)
                .nightReadingFilter(night)
                .zIndex(10)
            }

            if !isVerticalMode {
                HiddenVolumeViewHost(controller: volumeKeys)
                    .frame(width: 1, height: 1)
                    .allowsHitTesting(false)
                    .zIndex(5)
            }
        }
        .background(Color.black)
        .task(id: settingsKey) {
            await prepareForDisplay()
        }
        .onChange(of: currentSlot) { _, newSlot in
            guard newSlot >= 0, newSlot < slots.count else { return }
            if isScrubbing {
                ensureFastLoaded(newSlot)
                return
            }
            resumeBannerDismissed = true
            history.update(key: documentKey, index: primaryRawPage, total: source.pageCount)
            loadAroundSlot(newSlot)
            if images[newSlot] == nil {
                ensureFastLoaded(newSlot)
            }
        }
        .onChange(of: settings.volumeKeysEnabled) { _, enabled in
            configureVolumeKeys(enabled && !isVerticalMode && scenePhase == .active)
        }
        .onChange(of: settings.preloadPages) { _, _ in
            guard !isVerticalMode else { return }
            loadAroundSlot(currentSlot)
        }
        .onChange(of: settings.doublePageEnabled) { oldValue, newValue in
            remapSlotForCurrentSpread(oldValue: oldValue, newValue: newValue)
        }
        .onChange(of: isVerticalMode) { _, vertical in
            configureVolumeKeys(settings.volumeKeysEnabled && !vertical && scenePhase == .active)
        }
        .onChange(of: scenePhase) { _, phase in
            // 后台时停掉静音保活播放，避免配合 audio 后台模式让 App 常驻耗电
            if phase == .active {
                configureVolumeKeys(settings.volumeKeysEnabled && !isVerticalMode)
            } else {
                volumeKeys.stop()
            }
        }
        .onAppear {
            configureVolumeKeys(settings.volumeKeysEnabled && !isVerticalMode && scenePhase == .active)
        }
        .onDisappear {
            volumeKeys.stop()
            thumbnailPrefetchTask?.cancel()
            thumbnailPrefetchTask = nil
        }
        .sheet(isPresented: $showBookmarks) {
            BookmarksSheet(
                documentKey: documentKey,
                totalPages: source.pageCount,
                onSelect: { page in
                    resumeBannerDismissed = true
                    jumpToRawPage(page)
                }
            )
        }
    }

    private var pagedContent: some View {
        ZStack {
            GeometryReader { geometry in
                MangaPagingView(
                    pageCount: slotCount,
                    size: geometry.size,
                    images: displayImages,
                    index: $currentSlot,
                    onRequestAround: { slot in
                        loadAroundSlot(slot)
                    },
                    onReachEnd: onReachEnd,
                    onReachStart: onReachStart,
                    doubleTapZoomEnabled: settings.doubleTapZoomEnabled,
                    pinchZoomEnabled: settings.pinchZoomEnabled,
                    animatePaging: !isScrubbing,
                    onTapZone: { zone in
                        handleTapZone(zone)
                    },
                    onZoomGesture: { point, scale in
                        handleZoomGesture(point: point, scale: scale)
                    }
                )
                .nightReadingFilter(night)
                .onAppear {
                    handleViewSize(geometry.size)
                }
                .onChange(of: geometry.size) { _, newSize in
                    handleViewSize(newSize)
                }
            }
            .ignoresSafeArea()

            if slotCount == 0 {
                ContentUnavailableView(
                    "没有可显示的页面",
                    systemImage: "book",
                    description: Text("这个文件里没有找到可显示的页面")
                )
                .foregroundStyle(.white)
            } else if displayImages[currentSlot] == nil {
                ProgressView()
                    .tint(.white)
            }

            if !controlsHidden, slotCount > 0 {
                VStack(spacing: 0) {
                    if let target = resumeTarget {
                        resumeButton(target: target)
                            .padding(.top, 10)
                    }
                    Spacer()
                    bottomBar
                }
                .transition(.opacity)
            }
        }
    }

    // MARK: - 继续阅读

    private var resumeTarget: Int? {
        guard !resumeBannerDismissed, source.pageCount > 1 else { return nil }
        guard let stored = history.resumeIndex(for: URL(fileURLWithPath: documentKey)) else { return nil }
        guard let record = history.record(forKey: documentKey), !record.markedRead else { return nil }
        let target = min(max(stored, 0), source.pageCount - 1)
        guard target > 0 else { return nil }
        let targetSlot = slotIndex(forRaw: target, in: slots)
        guard targetSlot != currentSlot else { return nil }
        return target
    }

    private func resumeButton(target: Int) -> some View {
        Button {
            resumeBannerDismissed = true
            jumpToRawPage(target)
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "play.fill")
                    .font(.caption.weight(.bold))
                Text("继续阅读 第 \(target + 1) 页")
                    .font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color.accentColor.opacity(0.95), in: Capsule())
            .shadow(color: .black.opacity(0.45), radius: 8, y: 3)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 底部栏

    private var displaySlot: Int {
        isScrubbing ? scrubSlot : currentSlot
    }

    private var pageLabelText: String {
        let slot = displaySlot
        guard slot >= 0, slot < slots.count else { return "0 / \(source.pageCount)" }
        let pages = slots[slot]
        if pages.count == 1 {
            return "\(pages[0] + 1) / \(source.pageCount)"
        }
        return "\(pages[0] + 1)-\(pages[1] + 1) / \(source.pageCount)"
    }

    private var sliderBinding: Binding<Double> {
        Binding(
            get: { Double(isScrubbing ? scrubSlot : currentSlot) },
            set: { newValue in
                guard slotCount > 0 else { return }
                let target = min(max(Int(newValue.rounded()), 0), slotCount - 1)
                scrubTo(target)
            }
        )
    }

    private var isCurrentBookmarked: Bool {
        bookmarks.isBookmarked(key: documentKey, page: primaryRawPage)
    }

    private var bottomBar: some View {
        VStack(spacing: 6) {
            HStack(spacing: 16) {
                if settings.bookmarksEnabled {
                    Button {
                        bookmarks.toggle(key: documentKey, page: primaryRawPage)
                    } label: {
                        Image(systemName: isCurrentBookmarked ? "bookmark.fill" : "bookmark")
                            .foregroundStyle(isCurrentBookmarked ? Color.orange : Color.white)
                    }
                    .accessibilityLabel(isCurrentBookmarked ? "取消书签" : "添加书签")

                    Button {
                        showBookmarks = true
                    } label: {
                        Image(systemName: "list.bullet")
                            .foregroundStyle(.white)
                    }
                    .accessibilityLabel("书签列表")
                }

                Text(pageLabelText)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.white)

                if settings.verticalScrollEnabled {
                    Button {
                        switchToVertical()
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                            .foregroundStyle(.white)
                    }
                    .accessibilityLabel("纵向连续滚动")
                }

                if settings.doublePageEnabled, isLandscape {
                    Button {
                        toggleSpreadMode()
                    } label: {
                        Image(systemName: effectiveSpread ? "rectangle.split.2x1.fill" : "rectangle.split.2x1")
                            .foregroundStyle(effectiveSpread ? Color.yellow : Color.white)
                    }
                    .accessibilityLabel(effectiveSpread ? "切回单页" : "双页拼页")
                }
            }

            if slotCount > 1 {
                Slider(
                    value: sliderBinding,
                    in: 0...Double(slotCount - 1),
                    step: 1,
                    onEditingChanged: { editing in
                        if editing {
                            beginScrub()
                        } else {
                            endScrub()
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
        .liquidGlass(cornerRadius: 22, variant: .clear, fallbackDark: true)
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }

    // MARK: - 进度条拖动（主画面实时跳转）

    private func beginScrub() {
        guard !isScrubbing else { return }
        scrubSlot = currentSlot
        isScrubbing = true
    }

    private func scrubTo(_ target: Int) {
        guard target >= 0, target < slotCount else { return }
        if !isScrubbing {
            scrubSlot = currentSlot
            isScrubbing = true
        }
        let targetChanged = (scrubSlot != target)
        scrubSlot = target
        guard settings.liveSliderScrub else { return }
        if targetChanged {
            fastVersion += 1
        }

        // 已有高清/低清/缩略图就直接显示目标页；没有的话先保留当前画面，不切到黑页，
        // 等目标页缩略图渲染完再跳过去。
        if images[target] == nil, fastImages[target] == nil,
           let thumb = scrubThumbnails.image(for: target) {
            storeFastImage(thumb, for: target)
        }
        if displayImages[target] != nil {
            if currentSlot != target {
                currentSlot = target
            }
            return
        }
        // 拖动过程中同一时间只渲染一张；正在渲染的旧任务结束后立刻接着渲染最新目标
        ensureFastLoaded(target)
    }

    private func endScrub() {
        guard isScrubbing else { return }
        let target = min(max(scrubSlot, 0), max(slotCount - 1, 0))
        isScrubbing = false
        if currentSlot != target {
            // 松手时优先用已有的小缩略图顶上，避免切页瞬间黑屏
            if images[target] == nil, fastImages[target] == nil,
               let thumb = scrubThumbnails.image(for: target) {
                storeFastImage(thumb, for: target)
            }
            currentSlot = target
            ensureFastLoaded(target)
        } else if slotCount > 0 {
            resumeBannerDismissed = true
            history.update(key: documentKey, index: primaryRawPage, total: source.pageCount)
            loadAroundSlot(target)
            ensureFastLoaded(target)
        }
    }

    private func jumpToRawPage(_ rawPage: Int) {
        let clampedRaw = min(max(rawPage, 0), max(source.pageCount - 1, 0))
        let targetSlot = slotIndex(forRaw: clampedRaw, in: slots)
        if targetSlot != currentSlot {
            currentSlot = targetSlot
        } else {
            history.update(key: documentKey, index: primaryRawPage, total: source.pageCount)
            loadAroundSlot(targetSlot)
        }
    }

    private func goNextSlot() {
        guard slotCount > 0 else { return }
        if currentSlot < slotCount - 1 {
            resumeBannerDismissed = true
            currentSlot += 1
        } else {
            onReachEnd?()
        }
    }

    private func goPrevSlot() {
        guard slotCount > 0 else { return }
        if currentSlot > 0 {
            resumeBannerDismissed = true
            currentSlot -= 1
        } else {
            onReachStart?()
        }
    }

    // MARK: - 点击、缩放、音量键

    private func handleTapZone(_ zone: ReaderTapZone) {
        guard zoomRequest == nil, !isScrubbing else { return }
        // 与小说阅读交互保持一致：控制栏显示时，点屏幕任意位置都先收起界面，不触发翻页。
        if !controlsHidden {
            setControlsHidden(true)
            return
        }
        switch zone {
        case .center:
            setControlsHidden(false)
        case .left, .right:
            guard settings.tapZonesEnabled else { return }
            let action = (zone == .left) ? settings.tapLeftAction : settings.tapRightAction
            switch action {
            case .next:
                goNextSlot()
            case .previous:
                goPrevSlot()
            case .none:
                break
            }
        }
    }

    private func setControlsHidden(_ hidden: Bool) {
        guard controlsHidden != hidden else { return }
        withAnimation(.easeInOut(duration: 0.18)) {
            controlsHidden = hidden
        }
    }

    private func handleZoomGesture(point: CGPoint, scale: CGFloat) {
        guard !isVerticalMode else { return }
        let merged = displayImages
        guard let image = merged[currentSlot] else { return }
        zoomRequest = ZoomRequest(
            image: image,
            focus: point,
            initialScale: scale,
            doubleTapEnabled: settings.doubleTapZoomEnabled,
            pinchEnabled: settings.pinchZoomEnabled
        )
    }

    private func configureVolumeKeys(_ enabled: Bool) {
        if enabled {
            volumeKeys.onVolumeUp = { [self] in
                guard !isVerticalMode, zoomRequest == nil, !isScrubbing else { return }
                goPrevSlot()
            }
            volumeKeys.onVolumeDown = { [self] in
                guard !isVerticalMode, zoomRequest == nil, !isScrubbing else { return }
                goNextSlot()
            }
            volumeKeys.start()
        } else {
            volumeKeys.stop()
        }
    }

    // MARK: - 纵向模式 / 双页拼页切换

    private func switchToVertical() {
        controlsHidden = false
        isVerticalMode = true
    }

    private func switchBackToPaged(rawPage: Int) {
        let clampedRaw = min(max(rawPage, 0), max(source.pageCount - 1, 0))
        let targetSlot = slotIndex(forRaw: clampedRaw, in: slots)
        isVerticalMode = false
        resumeBannerDismissed = true
        if targetSlot != currentSlot {
            currentSlot = targetSlot
        } else {
            history.update(key: documentKey, index: clampedRaw, total: source.pageCount)
            loadAroundSlot(targetSlot)
        }
    }

    private func toggleSpreadMode() {
        guard settings.doublePageEnabled, isLandscape else { return }
        let oldRaw = primaryRawPage
        let newSpread = !effectiveSpread
        isSpreadMode = newSpread
        let newSlots = makeSlots(spread: newSpread)
        currentSlot = slotIndex(forRaw: oldRaw, in: newSlots)
    }

    private func remapSlotForCurrentSpread(oldValue: Bool, newValue: Bool) {
        // onChange 触发时 settings 已经变成新值，所以旧槽位要按 oldValue 重新计算
        let oldSpread = isSpreadMode && isLandscape && oldValue
        let oldSlots = makeSlots(spread: oldSpread)
        guard currentSlot >= 0, currentSlot < oldSlots.count else { return }
        let oldRaw = oldSlots[currentSlot].first ?? 0
        let newSpread = isSpreadMode && isLandscape && newValue
        let newSlots = makeSlots(spread: newSpread)
        let target = slotIndex(forRaw: oldRaw, in: newSlots)
        if target != currentSlot {
            currentSlot = target
        }
    }

    // MARK: - 尺寸 / 横竖屏变化

    private func handleViewSize(_ size: CGSize) {
        guard size.width > 1, size.height > 1 else { return }
        let changed = abs(size.width - viewSize.width) > 1 || abs(size.height - viewSize.height) > 1
        let newLandscape = size.width > size.height * 1.05
        if !changed && newLandscape == isLandscape { return }

        let oldRaw = primaryRawPage
        let newSpread = isSpreadMode && newLandscape && settings.doublePageEnabled
        let newSlots = makeSlots(spread: newSpread)
        let targetSlot = slotIndex(forRaw: oldRaw, in: newSlots)

        viewSize = size
        isLandscape = newLandscape
        if targetSlot != currentSlot {
            currentSlot = targetSlot
        }
    }

    private func viewportSize() -> CGSize {
        let size = (viewSize.width > 1 && viewSize.height > 1) ? viewSize : UIScreen.main.bounds.size
        let scale = UIScreen.main.scale
        return CGSize(width: max(size.width * scale, 1), height: max(size.height * scale, 1))
    }

    // MARK: - 加载与渲染

    @MainActor
    private func prepareForDisplay() async {
        renderVersion += 1
        fastVersion += 1
        fastActiveToken += 1
        images = [:]
        fastImages = [:]
        fastCacheOrder = []
        fastPendingSlot = nil
        fastRenderInFlight = false
        loadingSlots = []
        zoomRequest = nil
        thumbnailPrefetchTask?.cancel()
        thumbnailPrefetchTask = nil
        scrubThumbnails.removeAll()
        guard !slots.isEmpty else { return }
        currentSlot = min(max(currentSlot, 0), slots.count - 1)

        // 没有记录时先记下当前页；已有记录不覆盖，避免刚打开时把上次进度重置
        if history.record(forKey: documentKey) == nil {
            history.update(key: documentKey, index: primaryRawPage, total: source.pageCount)
        }
        loadAroundSlot(currentSlot)
        startThumbnailPrefetch()
    }

    private func loadAroundSlot(_ slot: Int) {
        guard !slots.isEmpty else { return }
        let clamped = min(max(slot, 0), slots.count - 1)
        let radius = min(max(settings.preloadPages, 2), 5)
        ensureLoaded(clamped, highPriority: true)
        if radius > 0 {
            for distance in 1...radius {
                ensureLoaded(clamped + distance)
                ensureLoaded(clamped - distance)
            }
        }

        let keepDistance = radius + 1
        let kept = (clamped - keepDistance)...(clamped + keepDistance)
        for key in Array(images.keys) where !kept.contains(key) {
            images.removeValue(forKey: key)
        }
        for key in Array(fastImages.keys) where images[key] != nil {
            fastImages.removeValue(forKey: key)
            fastCacheOrder.removeAll { $0 == key }
        }
        trimFastCache()
    }

    /// 后台把整本的极小缩略图按离当前页由近到远生成好，进度条快滑时可以直接命中，避免黑屏。
    private func startThumbnailPrefetch() {
        guard !slots.isEmpty else { return }
        let slotList = slots
        let source = source
        let autoCrop = settings.autoCropEnabled
        let spread = effectiveSpread
        let full = viewportSize()
        let maxSide = max(full.width, full.height, 1)
        let scale = min(1, 220 / maxSide)
        let viewport = CGSize(width: max(full.width * scale, 1), height: max(full.height * scale, 1))
        let count = slotList.count
        let center = min(max(currentSlot, 0), count - 1)
        var order: [Int] = []
        order.reserveCapacity(count)
        order.append(center)
        if count > 1 {
            for distance in 1..<count {
                let next = center + distance
                if next < count { order.append(next) }
                let prev = center - distance
                if prev >= 0 { order.append(prev) }
                if order.count >= count { break }
            }
        }
        let cache = scrubThumbnails
        thumbnailPrefetchTask?.cancel()
        thumbnailPrefetchTask = Task {
            // 先让当前页的高清渲染拿到 CPU，再慢慢补齐全本缩略图
            try? await Task.sleep(nanoseconds: 180_000_000)
            guard !Task.isCancelled else { return }
            for slot in order {
                if Task.isCancelled { return }
                if cache.image(for: slot) != nil { continue }
                let pages = slotList[slot]
                let loaded = await Task.detached(priority: .utility) { () -> UIImage? in
                    PagedReader.renderSlot(
                        pages: pages,
                        source: source,
                        autoCrop: autoCrop,
                        smoothing: false,
                        viewport: viewport,
                        spread: spread
                    )
                }.value
                if Task.isCancelled { return }
                if let loaded {
                    cache.store(loaded, for: slot)
                }
            }
        }
    }

    private func ensureLoaded(_ slot: Int, highPriority: Bool = false) {
        guard slot >= 0, slot < slots.count else { return }
        guard images[slot] == nil, !loadingSlots.contains(slot) else { return }
        loadingSlots.insert(slot)

        let version = renderVersion
        let pages = slots[slot]
        let source = source
        let autoCrop = settings.autoCropEnabled
        let smoothing = settings.smoothingEnabled
        let spread = effectiveSpread
        let viewport = viewportSize()

        Task {
            let loaded = await Task.detached(priority: highPriority ? .userInitiated : .utility) { () -> UIImage? in
                PagedReader.renderSlot(
                    pages: pages,
                    source: source,
                    autoCrop: autoCrop,
                    smoothing: smoothing,
                    viewport: viewport,
                    spread: spread
                )
            }.value
            guard renderVersion == version else { return }
            loadingSlots.remove(slot)
            if let loaded {
                images[slot] = loaded
                fastImages.removeValue(forKey: slot)
                fastCacheOrder.removeAll { $0 == slot }
            }
        }
    }

    private func ensureFastLoaded(_ slot: Int) {
        guard slot >= 0, slot < slots.count else { return }
        guard images[slot] == nil, fastImages[slot] == nil else { return }
        fastPendingSlot = slot
        if !fastRenderInFlight {
            startFastRenderIfNeeded()
        }
    }

    /// 一次只跑一个低清渲染任务；拖动时更新的最新目标会等当前任务结束后再渲染。
    private func startFastRenderIfNeeded() {
        guard !fastRenderInFlight, let slot = fastPendingSlot else { return }
        guard slot >= 0, slot < slots.count else {
            fastPendingSlot = nil
            return
        }
        guard images[slot] == nil, fastImages[slot] == nil else {
            fastPendingSlot = nil
            return
        }
        fastPendingSlot = nil
        fastRenderInFlight = true
        fastActiveToken += 1
        let token = fastActiveToken
        let version = fastVersion
        let pages = slots[slot]
        let source = source
        let autoCrop = settings.autoCropEnabled
        let spread = effectiveSpread
        let full = viewportSize()
        let maxSide = max(full.width, full.height, 1)
        let scale = min(1, 240 / maxSide)
        let viewport = CGSize(width: max(full.width * scale, 1), height: max(full.height * scale, 1))

        Task {
            let loaded = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                PagedReader.renderSlot(
                    pages: pages,
                    source: source,
                    autoCrop: autoCrop,
                    smoothing: false,
                    viewport: viewport,
                    spread: spread
                )
            }.value
            guard fastActiveToken == token else { return }
            fastRenderInFlight = false
            if fastVersion == version, let loaded, images[slot] == nil, fastImages[slot] == nil {
                storeFastImage(loaded, for: slot)
                if isScrubbing, settings.liveSliderScrub, scrubSlot == slot, currentSlot != slot {
                    currentSlot = slot
                }
            }
            startFastRenderIfNeeded()
        }
    }

    private func storeFastImage(_ image: UIImage, for slot: Int) {
        fastImages[slot] = image
        fastCacheOrder.removeAll { $0 == slot }
        fastCacheOrder.append(slot)
        trimFastCache()
    }

    private func trimFastCache() {
        let limit = max(12, settings.preloadPages * 4 + 4)
        while fastCacheOrder.count > limit {
            let evicted = fastCacheOrder.removeFirst()
            if images[evicted] == nil {
                fastImages.removeValue(forKey: evicted)
            }
        }
        // 清掉已经不在缓存顺序里的孤立项
        for key in Array(fastImages.keys) where !fastCacheOrder.contains(key) {
            fastImages.removeValue(forKey: key)
        }
    }

    /// 渲染一个槽位：单页直接渲染；双页拼页把右页和左页并排合成一张图。
    private nonisolated static func renderSlot(
        pages: [Int],
        source: PageSource,
        autoCrop: Bool,
        smoothing: Bool,
        viewport: CGSize,
        spread: Bool
    ) -> UIImage? {
        guard !pages.isEmpty else { return nil }
        if pages.count == 1 || !spread {
            return PageRenderer.render(
                source: source,
                index: pages[0],
                autoCrop: autoCrop,
                smoothing: smoothing,
                viewport: viewport
            )
        }

        let halfWidth = max(viewport.width / 2, 1)
        let halfViewport = CGSize(width: halfWidth, height: max(viewport.height, 1))
        guard let rightImage = PageRenderer.render(
            source: source,
            index: pages[0],
            autoCrop: autoCrop,
            smoothing: smoothing,
            viewport: halfViewport
        ) else { return nil }
        guard let leftImage = PageRenderer.render(
            source: source,
            index: pages[1],
            autoCrop: autoCrop,
            smoothing: smoothing,
            viewport: halfViewport
        ) else { return nil }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: viewport, format: format)
        return renderer.image { context in
            UIColor.black.setFill()
            context.fill(CGRect(origin: .zero, size: viewport))
            // 日漫从右往左：pages[0] 在右半边，pages[1] 在左半边
            let rightRect = CGRect(x: halfWidth, y: 0, width: halfWidth, height: viewport.height)
            let leftRect = CGRect(x: 0, y: 0, width: halfWidth, height: viewport.height)
            rightImage.draw(in: PagedReader.aspectFitRect(for: rightImage, in: rightRect))
            leftImage.draw(in: PagedReader.aspectFitRect(for: leftImage, in: leftRect))
        }
    }

    private nonisolated static func aspectFitRect(for image: UIImage, in bounds: CGRect) -> CGRect {
        let iw = image.size.width
        let ih = image.size.height
        guard iw > 0, ih > 0, bounds.width > 0, bounds.height > 0 else { return bounds }
        let scale = min(bounds.width / iw, bounds.height / ih)
        let w = iw * scale
        let h = ih * scale
        return CGRect(
            x: bounds.midX - w / 2,
            y: bounds.midY - h / 2,
            width: w,
            height: h
        )
    }
}

/// 进度条快滑时用的极小缩略图缓存。只用引用保存，不触发 SwiftUI 刷新。
final class ScrubThumbnailCache {
    private let cache = NSCache<NSNumber, UIImage>()

    init() {
        cache.countLimit = 500
    }

    func image(for slot: Int) -> UIImage? {
        cache.object(forKey: NSNumber(value: slot))
    }

    func store(_ image: UIImage, for slot: Int) {
        cache.setObject(image, forKey: NSNumber(value: slot))
    }

    func removeAll() {
        cache.removeAllObjects()
    }
}
