import SwiftUI
import UIKit
import Combine

private struct NovelSelectionState: Equatable {
    let quote: String
    let occurrence: Int
    let startOffset: Int
}

private struct NovelSearchResult: Identifiable, Equatable {
    let chapterIndex: Int
    let chapterTitle: String
    let quote: String
    let occurrence: Int
    let startOffset: Int
    let snippet: String
    let chapterFraction: Double

    var id: String { "\(chapterIndex)-\(startOffset)-\(quote.hashValue)" }
}

private struct NoteDraft: Identifiable {
    let id: UUID
    let existingNoteID: UUID?
    let chapterIndex: Int
    let chapterTitle: String
    let quote: String
    let occurrence: Int
    let startOffset: Int
    var note: String
}

private enum NovelSheet: Identifiable {
    case toc
    case search
    case bookmarks
    case notes
    case settings
    case noteEditor(NoteDraft)

    var id: String {
        switch self {
        case .toc: return "toc"
        case .search: return "search"
        case .bookmarks: return "bookmarks"
        case .notes: return "notes"
        case .settings: return "settings"
        case .noteEditor(let draft): return "note-\(draft.id.uuidString)"
        }
    }
}

private final class NovelSaveDebouncer: ObservableObject {
    private var workItem: DispatchWorkItem?

    func schedule(after delay: TimeInterval = 0.6, _ action: @escaping () -> Void) {
        workItem?.cancel()
        let item = DispatchWorkItem(block: action)
        workItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    func cancel() {
        workItem?.cancel()
        workItem = nil
    }
}

struct NovelReaderView: View {
    let url: URL

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var settings: NovelSettingsStore
    @EnvironmentObject private var library: NovelLibraryStore
    @StateObject private var model = NovelReaderModel()
    @StateObject private var tts = NovelTTSController()
    @StateObject private var saveDebouncer = NovelSaveDebouncer()
    @AppStorage(ReadingContinuationPreferences.enabledKey) private var autoResumeEnabled = true
    @ObservedObject private var night = NightReadingStore.shared

    @State private var chapterIndex = 0
    @State private var chapterFraction: Double = 0
    @State private var percent = 0
    @State private var viewFileURL: URL?
    @State private var readAccessDir: URL?
    @State private var config: NovelWebConfig = NovelWebConfig(
        mode: "scroll",
        original: false,
        fontSize: 19,
        lineHeight: 1.6,
        paragraphSpacing: 12,
        pageMargin: 20,
        indent: true,
        alignment: "justify",
        fontFamily: "-apple-system, 'PingFang SC', sans-serif",
        background: "#FBF9F3",
        foreground: "#212121",
        isDark: false
    )
    @State private var lastAppliedConversion: NovelConversionMode = .none
    @State private var highlights: [NovelViewHighlight] = []
    @State private var restoreToken = UUID()
    @State private var restoreFraction: Double = 0
    @State private var jumpTarget: NovelJumpTarget?
    @State private var clearSelectionToken = UUID()

    @State private var webState = NovelWebState(page: 0, totalPages: 1, fraction: 0, snippet: "")
    @State private var webReady = false
    @State private var chapterTransitionDirection = 0
    @State private var selection: NovelSelectionState?
    @State private var zoomRequest: ZoomRequest?

    @State private var searchText = ""
    @State private var searchResults: [NovelSearchResult] = []
    @State private var isSearching = false
    @State private var activeSheet: NovelSheet?

    @State private var controlsVisible = false
    @State private var isScrubbing = false
    @State private var scrubValue: Double = 0
    @State private var didSetup = false
    @State private var webErrorMessage: String?

    private let accentColor = Color(red: 0.92, green: 0.70, blue: 0.24)

    // MARK: - Derived values

    private var currentChapter: NovelChapter? {
        guard let book = model.book, chapterIndex >= 0, chapterIndex < book.chapters.count else {
            return nil
        }
        return book.chapters[chapterIndex]
    }

    private var isOriginalLayout: Bool {
        model.book?.format == .epub && settings.epubLayoutMode == .original
    }

    /// 夜间阅读开启时，把主题的纸面 / 文字颜色直接乘上暖色滤镜，算出实际使用的小说配色。
    /// 原书排版不读取主题色，改用 colorMultiply 作用在网页视图上。
    private var effectiveBackgroundColor: UIColor {
        if isOriginalLayout {
            return night.isEnabled ? night.filtered(.white) : .white
        }
        let base = settings.theme.backgroundColor
        return night.isEnabled ? night.filtered(base) : base
    }

    private var effectiveForegroundColor: UIColor {
        let base = settings.theme.textColor
        return night.isEnabled ? night.filtered(base) : base
    }

    private var webContentTint: Color {
        (isOriginalLayout && night.isEnabled) ? night.multiplyColor : Color.white
    }

    private var desiredConfig: NovelWebConfig {
        let original = isOriginalLayout
        return NovelWebConfig(
            mode: settings.readingMode == .paged ? "paged" : "scroll",
            original: original,
            fontSize: settings.fontSize,
            lineHeight: settings.lineHeight,
            paragraphSpacing: settings.paragraphSpacing,
            pageMargin: settings.pageMargin,
            indent: settings.firstLineIndent,
            alignment: settings.alignment.cssValue,
            fontFamily: settings.fontChoice.cssFamily,
            background: effectiveBackgroundColor.novelHexRGB,
            foreground: effectiveForegroundColor.novelHexRGB,
            isDark: settings.theme.isDark
        )
    }

    private var desiredConversion: NovelConversionMode {
        guard let book = model.book else { return .none }
        if book.format == .txt {
            return settings.chineseConversion
        }
        return settings.epubLayoutMode == .custom ? settings.chineseConversion : .none
    }

    private var pageBackground: Color {
        Color(uiColor: effectiveBackgroundColor)
    }

    private var tocItems: [NovelTOCItem] {
        guard let book = model.book else { return [] }
        if !book.toc.isEmpty {
            return book.toc
        }
        return book.chapters.map { chapter in
            NovelTOCItem(id: chapter.id, title: chapter.title, chapterIndex: chapter.id, anchor: nil, depth: 0)
        }
    }

    private var isBookmarkedCurrent: Bool {
        library.currentPositionBookmark(for: url, chapterIndex: chapterIndex, fraction: chapterFraction) != nil
    }

    private var ttsActive: Bool {
        tts.isSpeaking || tts.isPaused
    }

    private var displayPercent: Int {
        if isScrubbing {
            return percentFor(chapterIndex: chapterIndex, fraction: scrubValue)
        }
        return percent
    }

    private var progressLabel: String {
        if isScrubbing {
            return "\(displayPercent)%"
        }
        if settings.readingMode == .paged {
            let total = max(webState.totalPages, 1)
            let page = min(max(webState.page + 1, 1), total)
            return "\(page)/\(total)"
        }
        return "\(percent)%"
    }

    // MARK: - Body

    var body: some View {
        ZStack(alignment: .top) {
            pageBackground
                .ignoresSafeArea()

            mainContent

            if model.phase == .loaded, viewFileURL != nil {
                if controlsVisible {
                    chromeOverlay
                        .transition(.opacity)
                        .zIndex(5)
                }
                if let selection {
                    selectionBar(selection)
                        .zIndex(6)
                }
                if ttsActive {
                    ttsFloatingBar
                        .zIndex(4)
                }
            } else {
                loadingBackButton
            }

            if let zoomRequest {
                ZoomOverlayView(request: zoomRequest) {
                    self.zoomRequest = nil
                }
                .zIndex(20)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
        .preferredColorScheme(desiredConfig.original ? .light : settings.theme.colorScheme)
        .task(id: url) {
            guard !didSetup else { return }
            didSetup = true
            let rules = NovelParseRules(
                useCustomChapterRegex: settings.txtUseCustomChapterRule,
                customChapterRegex: settings.txtChapterRegex,
                replacementsEnabled: settings.replacementRulesEnabled,
                replacements: settings.replacementRules
            )
            await model.load(url: url, rules: rules)
            if Task.isCancelled {
                model.cleanup()
            }
        }
        .onChange(of: model.phase) { _, newPhase in
            if newPhase == .loaded {
                handleBookLoaded()
            }
        }
        .onReceive(settings.objectWillChange) { _ in
            DispatchQueue.main.async {
                self.syncRenderState()
            }
        }
        .onReceive(night.objectWillChange) { _ in
            DispatchQueue.main.async {
                self.syncRenderState()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            saveProgressNow()
        }
        .onDisappear {
            saveProgressNow()
            saveDebouncer.cancel()
            tts.deactivateSession()
            model.cleanup()
        }
        .sheet(item: $activeSheet) { sheet in
            sheetContent(sheet)
        }
        .alert("页面加载失败", isPresented: Binding(
            get: { webErrorMessage != nil },
            set: { if !$0 { webErrorMessage = nil } }
        )) {
            Button("好", role: .cancel) { webErrorMessage = nil }
        } message: {
            Text(webErrorMessage ?? "")
        }
    }

    // MARK: - Main content

    @ViewBuilder
    private var mainContent: some View {
        switch model.phase {
        case .idle, .loading:
            VStack(spacing: 14) {
                ProgressView()
                Text("正在加载小说…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .failed(let message):
            ContentUnavailableView {
                Label("打开失败", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("返回") {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }

        case .loaded:
            if let fileURL = viewFileURL, let accessDir = readAccessDir {
                NovelWebView(
                    loadKey: fileURL.path,
                    fileURL: fileURL,
                    readAccessDir: accessDir,
                    config: config,
                    chromeVisible: controlsVisible,
                    chapterDirection: chapterTransitionDirection,
                    highlights: highlights,
                    restoreToken: restoreToken.uuidString,
                    restoreFraction: restoreFraction,
                    jumpTarget: jumpTarget,
                    clearSelectionToken: clearSelectionToken.uuidString,
                    onState: { state in
                        handleWebState(state)
                    },
                    onEdge: { direction in
                        handleEdge(direction)
                    },
                    onToggleChrome: {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            controlsVisible.toggle()
                        }
                    },
                    onImage: { src in
                        handleImageTap(src)
                    },
                    onSelection: { info in
                        handleSelection(info)
                    },
                    onReady: {
                        webReady = true
                    },
                    onLoadError: { message in
                        webErrorMessage = message
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .colorMultiply(webContentTint)
            } else {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("正在排版…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var loadingBackButton: some View {
        VStack {
            HStack {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.body.weight(.semibold))
                        .frame(width: 38, height: 38)
                        .liquidGlass(cornerRadius: 19, variant: .clear)
                }
                .accessibilityLabel("返回")
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.top, 6)
            Spacer()
        }
    }

    // MARK: - Chrome

    private var chromeOverlay: some View {
        VStack(spacing: 0) {
            topBar
            Spacer(minLength: 0)
            bottomBar
        }
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.body.weight(.semibold))
                    .frame(width: 34, height: 34)
            }
            .accessibilityLabel("返回")

            VStack(alignment: .leading, spacing: 1) {
                Text(model.book?.title ?? "小说")
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                Text(currentChapter?.title ?? "")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if model.book?.format == .epub {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        settings.epubLayoutMode = settings.epubLayoutMode == .original ? .custom : .original
                    }
                } label: {
                    Text(settings.epubLayoutMode.shortTitle)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                }
                .accessibilityLabel(settings.epubLayoutMode == .original ? "切换到自定义排版" : "切换到原书排版")
            }

            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    settings.readingMode = settings.readingMode == .scroll ? .paged : .scroll
                }
            } label: {
                Image(systemName: settings.readingMode == .scroll ? "book" : "arrow.up.arrow.down")
                    .frame(width: 34, height: 34)
            }
            .accessibilityLabel(settings.readingMode == .scroll ? "切换到左右翻页" : "切换到上下滚动")

            Button {
                toggleBookmark()
            } label: {
                Image(systemName: isBookmarkedCurrent ? "bookmark.fill" : "bookmark")
                    .frame(width: 34, height: 34)
            }
            .accessibilityLabel(isBookmarkedCurrent ? "移除书签" : "添加书签")
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .liquidGlass(cornerRadius: 22, variant: .clear)
        .padding(.horizontal, 10)
        .padding(.top, 6)
    }

    private var bottomBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                Button {
                    goPreviousChapter()
                } label: {
                    Image(systemName: "backward.end")
                        .frame(width: 32, height: 28)
                }
                .disabled(chapterIndex <= 0)
                .opacity(chapterIndex <= 0 ? 0.35 : 1)
                .accessibilityLabel("上一章")

                Text(currentChapter?.title ?? "")
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)

                Button {
                    goNextChapter()
                } label: {
                    Image(systemName: "forward.end")
                        .frame(width: 32, height: 28)
                }
                .disabled(model.book.map { chapterIndex + 1 >= $0.chapters.count } ?? true)
                .opacity((model.book.map { chapterIndex + 1 >= $0.chapters.count } ?? true) ? 0.35 : 1)
                .accessibilityLabel("下一章")
            }

            HStack(spacing: 8) {
                Text(progressLabel)
                    .font(.caption.monospacedDigit())
                    .frame(width: 56, alignment: .trailing)

                Slider(
                    value: Binding(
                        get: { isScrubbing ? scrubValue : webState.fraction },
                        set: { newValue in
                            isScrubbing = true
                            scrubValue = newValue
                        }
                    ),
                    in: 0...1,
                    onEditingChanged: { editing in
                        if !editing {
                            commitScrub()
                        }
                    }
                )
                .tint(accentColor)

                Text("\(displayPercent)%")
                    .font(.caption.monospacedDigit())
                    .frame(width: 42, alignment: .leading)
            }

            HStack(spacing: 0) {
                bottomAction("目录", icon: "list.bullet") {
                    activeSheet = .toc
                }
                bottomAction("搜索", icon: "magnifyingglass") {
                    activeSheet = .search
                }
                bottomAction("书签", icon: "bookmark") {
                    activeSheet = .bookmarks
                }
                bottomAction("笔记", icon: "square.and.pencil") {
                    activeSheet = .notes
                }
                bottomAction(tts.isPaused ? "继续" : (tts.isSpeaking ? "暂停" : "听书"), icon: ttsActive ? "speaker.wave.2.fill" : "speaker.wave.2") {
                    toggleTTS()
                }
                bottomAction("设置", icon: "textformat.size") {
                    activeSheet = .settings
                }
            }
            .padding(.top, 2)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .liquidGlass(cornerRadius: 24, variant: .clear)
        .padding(.horizontal, 10)
        .padding(.bottom, 8)
    }

    private func bottomAction(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .medium))
                    .frame(height: 22)
                Text(title)
                    .font(.caption2)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func selectionBar(_ selection: NovelSelectionState) -> some View {
        VStack {
            Spacer()
            HStack(spacing: 8) {
                Button {
                    addHighlight(for: selection)
                } label: {
                    Label("高亮", systemImage: "highlighter")
                }
                Divider().frame(height: 18)
                Button {
                    startNote(for: selection)
                } label: {
                    Label("写笔记", systemImage: "square.and.pencil")
                }
                Divider().frame(height: 18)
                Button {
                    clearSelection()
                } label: {
                    Label("取消", systemImage: "xmark")
                }
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .liquidGlass(cornerRadius: 28, variant: .clear)
            .padding(.bottom, controlsVisible ? 120 : (ttsActive ? 80 : 22))
        }
        .transition(.opacity)
    }

    private var ttsFloatingBar: some View {
        VStack {
            Spacer()
            HStack(spacing: 10) {
                Image(systemName: tts.isPaused ? "pause.circle.fill" : "speaker.wave.2.fill")
                Text(tts.isPaused ? "听书已暂停" : "正在听书 \(settings.formattedTTSSpeed)")
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Menu {
                    Button("关闭定时") { tts.setSleepTimer(minutes: nil) }
                    Button("15 分钟后停止") { tts.setSleepTimer(minutes: 15) }
                    Button("30 分钟后停止") { tts.setSleepTimer(minutes: 30) }
                    Button("60 分钟后停止") { tts.setSleepTimer(minutes: 60) }
                } label: {
                    Image(systemName: tts.sleepMinutes == nil ? "timer" : "timer.circle.fill")
                        .frame(width: 28, height: 28)
                }
                Button {
                    tts.togglePlayPause(text: ttsTextForCurrentChapter(), rate: settings.ttsRate, voiceIdentifier: settings.ttsVoiceIdentifier)
                } label: {
                    Image(systemName: tts.isPaused ? "play.fill" : "pause.fill")
                        .frame(width: 28, height: 28)
                }
                Button {
                    stopTTS()
                } label: {
                    Image(systemName: "stop.fill")
                        .frame(width: 28, height: 28)
                }
            }
            .foregroundStyle(.primary)
            .font(.subheadline)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .liquidGlass(cornerRadius: 28, variant: .clear)
            .padding(.horizontal, 20)
            .padding(.bottom, controlsVisible ? 122 : (selection != nil ? 78 : 16))
        }
        .transition(.opacity)
    }

    // MARK: - Sheets

    @ViewBuilder
    private func sheetContent(_ sheet: NovelSheet) -> some View {
        switch sheet {
        case .toc:
            NovelTOCSheet(items: tocItems, currentChapterIndex: chapterIndex) { item in
                activeSheet = nil
                goToChapter(item.chapterIndex, fraction: 0, jumpAnchor: item.anchor)
            }
        case .search:
            NovelSearchSheet(
                initialQuery: searchText,
                results: searchResults,
                isSearching: isSearching,
                onSearch: { query in
                    searchText = query
                    performSearch(query)
                },
                onSelect: { result in
                    activeSheet = nil
                    jumpToSearchResult(result)
                }
            )
        case .bookmarks:
            NovelBookmarksSheet(
                bookmarks: library.bookmarks(for: url),
                onSelect: { bookmark in
                    activeSheet = nil
                    goToChapter(bookmark.chapterIndex, fraction: bookmark.fraction)
                },
                onDelete: { id in
                    library.removeBookmark(for: url, id: id)
                }
            )
        case .notes:
            NovelNotesSheet(
                notes: library.notes(for: url),
                onEdit: { note in
                    let draft = NoteDraft(
                        id: note.id,
                        existingNoteID: note.id,
                        chapterIndex: note.chapterIndex,
                        chapterTitle: note.chapterTitle,
                        quote: note.quote,
                        occurrence: note.occurrence,
                        startOffset: note.startOffset,
                        note: note.note
                    )
                    openNoteEditor(draft)
                },
                onDelete: { id in
                    library.removeNote(for: url, id: id)
                    refreshHighlights()
                }
            )
        case .settings:
            NovelSettingsView()
                .environmentObject(settings)
        case .noteEditor(let draft):
            NoteEditorSheet(draft: draft) { text in
                saveNoteDraft(draft, note: text)
            }
        }
    }

    // MARK: - Loading & configuration sync

    private func handleBookLoaded() {
        guard let book = model.book else { return }
        guard !book.chapters.isEmpty else {
            webErrorMessage = "这本小说没有可阅读的章节"
            return
        }
        let targetChapter: Int
        let targetFraction: Double
        if autoResumeEnabled, let progress = library.progress(for: url) {
            targetChapter = min(max(progress.chapterIndex, 0), book.chapters.count - 1)
            targetFraction = clampFraction(progress.chapterFraction)
        } else {
            targetChapter = 0
            targetFraction = 0
        }
        chapterIndex = targetChapter
        chapterFraction = targetFraction
        percent = percentFor(chapterIndex: targetChapter, fraction: targetFraction)
        config = desiredConfig
        lastAppliedConversion = desiredConversion
        chapterTransitionDirection = 0
        loadChapterFile(chapterIndex: targetChapter, fraction: targetFraction, conversion: desiredConversion)
    }

    private func syncRenderState() {
        guard model.phase == .loaded, model.book != nil, viewFileURL != nil else { return }
        let desired = desiredConfig
        let desiredConv = desiredConversion
        let originalChanged = desired.original != config.original
        let conversionChanged = desiredConv != lastAppliedConversion
        if originalChanged || conversionChanged {
            config = desired
            reloadCurrentChapter(preserveFraction: webState.fraction, conversion: desiredConv)
        } else if desired != config {
            config = desired
        }
    }

    private func reloadCurrentChapter(preserveFraction: Double, conversion: NovelConversionMode) {
        guard model.book != nil else { return }
        let fraction = clampFraction(preserveFraction)
        chapterFraction = fraction
        config = desiredConfig
        lastAppliedConversion = conversion
        chapterTransitionDirection = 0
        loadChapterFile(chapterIndex: chapterIndex, fraction: fraction, conversion: conversion)
    }

    private func loadChapterFile(chapterIndex: Int, fraction: Double, conversion: NovelConversionMode? = nil) {
        guard let book = model.book, chapterIndex >= 0, chapterIndex < book.chapters.count else { return }
        let chapter = book.chapters[chapterIndex]
        let conv = conversion ?? desiredConversion
        let originalLayout = book.format == .epub && settings.epubLayoutMode == .original

        let targetURL: URL
        let accessDir: URL

        if originalLayout, let originalURL = chapter.originalFileURL {
            targetURL = originalURL
            accessDir = book.readAccessDir
        } else {
            let html = NovelHTMLBuilder.buildHTML(
                chapter: chapter,
                book: book,
                settings: settings,
                conversion: conv,
                backgroundHex: effectiveBackgroundColor.novelHexRGB,
                foregroundHex: effectiveForegroundColor.novelHexRGB
            )
            let outputDir: URL?
            if book.format == .epub {
                outputDir = book.extractedDir ?? book.readAccessDir
            } else {
                outputDir = nil
            }
            guard let fileURL = model.makeViewFileURL(in: outputDir) else {
                webErrorMessage = "无法创建临时排版文件"
                return
            }
            do {
                try html.write(to: fileURL, atomically: true, encoding: .utf8)
            } catch {
                webErrorMessage = "写入排版文件失败：\(error.localizedDescription)"
                return
            }
            targetURL = fileURL
            accessDir = book.format == .epub ? book.readAccessDir : model.viewTempDir
        }

        let clamped = clampFraction(fraction)
        readAccessDir = accessDir
        viewFileURL = targetURL
        restoreFraction = clamped
        restoreToken = UUID()
        jumpTarget = nil
        selection = nil
        webReady = false
        webState = NovelWebState(page: 0, totalPages: 1, fraction: clamped, snippet: "")
        highlights = viewHighlights(forChapter: chapterIndex)
    }

    // MARK: - Web callbacks

    private func handleWebState(_ state: NovelWebState) {
        guard webReady else { return }
        webState = state
        let fraction = clampFraction(state.fraction)
        chapterFraction = fraction
        percent = percentFor(chapterIndex: chapterIndex, fraction: fraction)
        if !isScrubbing {
            scrubValue = fraction
        }
        scheduleProgressSave()
    }

    private func handleEdge(_ direction: Int) {
        guard let book = model.book else { return }
        if direction < 0 {
            guard chapterIndex > 0 else { return }
            goToChapter(chapterIndex - 1, fraction: 1.0)
        } else {
            guard chapterIndex + 1 < book.chapters.count else { return }
            goToChapter(chapterIndex + 1, fraction: 0.0)
        }
    }

    private func handleImageTap(_ src: String) {
        let imageURL = resolveImageURLString(src)
        let isData = src.hasPrefix("data:")
        DispatchQueue.global(qos: .userInitiated).async {
            var loadedImage: UIImage?
            if isData {
                if let comma = src.firstIndex(of: ",") {
                    let meta = String(src[src.startIndex..<comma])
                    let payload = String(src[src.index(after: comma)...])
                    if meta.contains("base64"), let data = Data(base64Encoded: payload, options: .ignoreUnknownCharacters) {
                        loadedImage = UIImage(data: data)
                    } else if let decoded = payload.removingPercentEncoding, let data = decoded.data(using: .utf8) {
                        loadedImage = UIImage(data: data)
                    }
                }
            } else if let imageURL {
                loadedImage = UIImage(contentsOfFile: imageURL.path)
            }
            guard let image = loadedImage else { return }
            DispatchQueue.main.async {
                let screen = UIScreen.main.bounds
                self.zoomRequest = ZoomRequest(
                    image: image,
                    focus: CGPoint(x: screen.midX, y: screen.midY),
                    initialScale: 1,
                    doubleTapEnabled: true,
                    pinchEnabled: true
                )
            }
        }
    }

    private func resolveImageURLString(_ src: String) -> URL? {
        if let url = URL(string: src), url.isFileURL {
            return url
        }
        if src.hasPrefix("/") {
            return URL(fileURLWithPath: src)
        }
        if let base = readAccessDir {
            let decoded = src.removingPercentEncoding ?? src
            return base.appendingPathComponent(decoded)
        }
        return nil
    }

    private func handleSelection(_ info: NovelSelectionInfo?) {
        guard let info, !info.quote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            selection = nil
            return
        }
        selection = NovelSelectionState(
            quote: info.quote,
            occurrence: info.occurrence,
            startOffset: info.startOffset
        )
    }

    // MARK: - Navigation & progress

    private func goToChapter(
        _ index: Int,
        fraction: Double,
        jumpAnchor: String? = nil,
        jumpQuote: (quote: String, occurrence: Int, startOffset: Int)? = nil,
        startTTS: Bool = false
    ) {
        guard let book = model.book, index >= 0, index < book.chapters.count else { return }
        if !startTTS && ttsActive {
            tts.stop(resetTimer: false)
        }
        saveProgressNow()
        let f = clampFraction(fraction)
        let oldIndex = chapterIndex
        chapterTransitionDirection = index == oldIndex + 1 ? 1 : (index == oldIndex - 1 ? -1 : 0)
        chapterIndex = index
        chapterFraction = f
        percent = percentFor(chapterIndex: index, fraction: f)
        selection = nil
        zoomRequest = nil
        loadChapterFile(chapterIndex: index, fraction: f, conversion: desiredConversion)
        if let jumpAnchor, !jumpAnchor.isEmpty {
            jumpTarget = NovelJumpTarget(
                id: UUID().uuidString,
                anchor: jumpAnchor,
                quote: nil,
                occurrence: 0,
                startOffset: 0
            )
        } else if let jumpQuote, !jumpQuote.quote.isEmpty {
            jumpTarget = NovelJumpTarget(
                id: UUID().uuidString,
                anchor: nil,
                quote: jumpQuote.quote,
                occurrence: jumpQuote.occurrence,
                startOffset: jumpQuote.startOffset
            )
        }
        saveProgressNow()
        if startTTS {
            speakChapter(at: index)
        }
    }

    private func goPreviousChapter() {
        guard model.book != nil, chapterIndex > 0 else { return }
        goToChapter(chapterIndex - 1, fraction: 0)
    }

    private func goNextChapter() {
        guard let book = model.book, chapterIndex + 1 < book.chapters.count else { return }
        goToChapter(chapterIndex + 1, fraction: 0)
    }

    private func restoreToFraction(_ fraction: Double) {
        guard model.book != nil else { return }
        let f = clampFraction(fraction)
        chapterFraction = f
        restoreFraction = f
        percent = percentFor(chapterIndex: chapterIndex, fraction: f)
        webState = NovelWebState(
            page: webState.page,
            totalPages: webState.totalPages,
            fraction: f,
            snippet: webState.snippet
        )
        restoreToken = UUID()
        saveProgressNow()
    }

    private func commitScrub() {
        let value = clampFraction(scrubValue)
        isScrubbing = false
        restoreToFraction(value)
    }

    private func clampFraction(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(max(value, 0), 1)
    }

    private func percentFor(chapterIndex index: Int, fraction: Double) -> Int {
        guard let book = model.book, !book.chapters.isEmpty else { return 0 }
        let idx = min(max(index, 0), book.chapters.count - 1)
        let totalChars = max(book.totalCharacters, 1)
        var before = 0
        if idx > 0 {
            for i in 0..<idx {
                before += max(book.chapters[i].plainText.count, 0)
            }
        }
        let chapterChars = max(book.chapters[idx].plainText.count, 0)
        let within = Double(chapterChars) * clampFraction(fraction)
        let overall = (Double(before) + within) / Double(totalChars)
        return min(max(Int((overall * 100).rounded()), 0), 100)
    }

    private func scheduleProgressSave() {
        let idx = chapterIndex
        let fraction = chapterFraction
        let percentValue = percent
        let libraryRef = library
        let bookURL = url
        saveDebouncer.schedule {
            libraryRef.saveProgress(
                for: bookURL,
                chapterIndex: idx,
                chapterFraction: fraction,
                percent: percentValue
            )
        }
    }

    private func saveProgressNow() {
        guard model.book != nil else { return }
        saveDebouncer.cancel()
        library.saveProgress(
            for: url,
            chapterIndex: chapterIndex,
            chapterFraction: chapterFraction,
            percent: percent
        )
    }

    // MARK: - Bookmark, notes, highlights

    private func toggleBookmark() {
        guard let chapter = currentChapter else { return }
        if let existing = library.currentPositionBookmark(for: url, chapterIndex: chapterIndex, fraction: chapterFraction) {
            library.removeBookmark(for: url, id: existing.id)
        } else {
            library.addBookmark(
                for: url,
                chapterIndex: chapterIndex,
                chapterTitle: chapter.title,
                fraction: chapterFraction,
                snippet: webState.snippet
            )
        }
    }

    private func viewHighlights(forChapter index: Int) -> [NovelViewHighlight] {
        library.notes(for: url)
            .filter { $0.chapterIndex == index }
            .map { note in
                NovelViewHighlight(
                    id: note.id.uuidString,
                    quote: note.quote,
                    occurrence: note.occurrence,
                    startOffset: note.startOffset
                )
            }
    }

    private func refreshHighlights() {
        highlights = viewHighlights(forChapter: chapterIndex)
    }

    private func addHighlight(for selection: NovelSelectionState) {
        guard let chapter = currentChapter else { return }
        library.addNote(
            for: url,
            chapterIndex: chapterIndex,
            chapterTitle: chapter.title,
            quote: selection.quote,
            note: "",
            occurrence: selection.occurrence,
            startOffset: selection.startOffset
        )
        refreshHighlights()
        clearSelection()
    }

    private func startNote(for selection: NovelSelectionState) {
        guard let chapter = currentChapter else { return }
        let draft = NoteDraft(
            id: UUID(),
            existingNoteID: nil,
            chapterIndex: chapterIndex,
            chapterTitle: chapter.title,
            quote: selection.quote,
            occurrence: selection.occurrence,
            startOffset: selection.startOffset,
            note: ""
        )
        activeSheet = .noteEditor(draft)
    }

    private func openNoteEditor(_ draft: NoteDraft) {
        activeSheet = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            self.activeSheet = .noteEditor(draft)
        }
    }

    private func saveNoteDraft(_ draft: NoteDraft, note: String) {
        if let existingID = draft.existingNoteID {
            library.updateNote(for: url, id: existingID, note: note)
        } else {
            library.addNote(
                for: url,
                chapterIndex: draft.chapterIndex,
                chapterTitle: draft.chapterTitle,
                quote: draft.quote,
                note: note,
                occurrence: draft.occurrence,
                startOffset: draft.startOffset
            )
            selection = nil
            clearSelectionToken = UUID()
        }
        refreshHighlights()
    }

    private func clearSelection() {
        selection = nil
        clearSelectionToken = UUID()
    }

    // MARK: - Search

    private func performSearch(_ query: String) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, let book = model.book else {
            searchResults = []
            isSearching = false
            return
        }
        isSearching = true
        let chapters = book.chapters
        DispatchQueue.global(qos: .userInitiated).async {
            var found: [NovelSearchResult] = []
            for (idx, chapter) in chapters.enumerated() {
                if found.count >= 200 { break }
                let ns = chapter.plainText as NSString
                if ns.length == 0 { continue }
                var searchRange = NSRange(location: 0, length: ns.length)
                while searchRange.length > 0 && found.count < 200 {
                    let r = ns.range(of: q, options: [], range: searchRange)
                    if r.location == NSNotFound { break }
                    let prefix = ns.substring(to: r.location)
                    let occurrence = max(prefix.components(separatedBy: q).count - 1, 0)
                    let snippetStart = max(0, r.location - 24)
                    let snippetEnd = min(ns.length, r.location + r.length + 48)
                    let snippet = ns.substring(with: NSRange(location: snippetStart, length: snippetEnd - snippetStart))
                        .replacingOccurrences(of: "\n", with: " ")
                    let fraction = Double(r.location) / Double(max(ns.length, 1))
                    found.append(NovelSearchResult(
                        chapterIndex: idx,
                        chapterTitle: chapter.title,
                        quote: q,
                        occurrence: occurrence,
                        startOffset: r.location,
                        snippet: snippet,
                        chapterFraction: min(max(fraction, 0), 1)
                    ))
                    let next = r.location + max(r.length, 1)
                    if next >= ns.length { break }
                    searchRange = NSRange(location: next, length: ns.length - next)
                }
            }
            DispatchQueue.main.async {
                self.searchResults = found
                self.isSearching = false
            }
        }
    }

    private func jumpToSearchResult(_ result: NovelSearchResult) {
        goToChapter(
            result.chapterIndex,
            fraction: result.chapterFraction,
            jumpQuote: (result.quote, result.occurrence, result.startOffset)
        )
    }

    // MARK: - TTS

    private func ttsTextForCurrentChapter() -> String {
        guard let chapter = currentChapter else { return "" }
        var text = chapter.plainText
        if let book = model.book, book.format == .txt || settings.epubLayoutMode == .custom {
            text = NovelTextUtilities.convertChinese(text, to: settings.chineseConversion)
        }
        return text
    }

    private func toggleTTS() {
        let text = ttsTextForCurrentChapter()
        if ttsActive {
            tts.togglePlayPause(text: text, rate: settings.ttsRate, voiceIdentifier: settings.ttsVoiceIdentifier)
        } else {
            tts.onFinish = { [self] in
                self.handleTTSChapterFinished()
            }
            tts.speak(text: text, rate: settings.ttsRate, voiceIdentifier: settings.ttsVoiceIdentifier)
        }
    }

    private func speakChapter(at index: Int) {
        guard let book = model.book, index >= 0, index < book.chapters.count else { return }
        let chapter = book.chapters[index]
        var text = chapter.plainText
        if book.format == .txt || settings.epubLayoutMode == .custom {
            text = NovelTextUtilities.convertChinese(text, to: settings.chineseConversion)
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        tts.onFinish = { [self] in
            self.handleTTSChapterFinished()
        }
        tts.speak(text: text, rate: settings.ttsRate, voiceIdentifier: settings.ttsVoiceIdentifier)
    }

    private func handleTTSChapterFinished() {
        guard settings.ttsAutoNextChapter,
              let book = model.book,
              chapterIndex + 1 < book.chapters.count else { return }
        goToChapter(chapterIndex + 1, fraction: 0, startTTS: true)
    }

    private func stopTTS() {
        tts.stop(resetTimer: true)
    }
}

// MARK: - Sheet views

private struct NovelTOCSheet: View {
    let items: [NovelTOCItem]
    let currentChapterIndex: Int
    let onSelect: (NovelTOCItem) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(items) { item in
                    Button {
                        onSelect(item)
                    } label: {
                        HStack(alignment: .top, spacing: 8) {
                            Text(item.title)
                                .font(item.depth == 0 ? .body : .callout)
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 4)
                            if item.chapterIndex == currentChapterIndex {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .padding(.leading, CGFloat(min(max(item.depth, 0), 4)) * 14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .listStyle(.plain)
            .navigationTitle("目录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}

private struct NovelBookmarksSheet: View {
    let bookmarks: [NovelBookmark]
    let onSelect: (NovelBookmark) -> Void
    let onDelete: (UUID) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if bookmarks.isEmpty {
                    ContentUnavailableView(
                        "还没有书签",
                        systemImage: "bookmark",
                        description: Text("阅读时点顶部的书签按钮，就能把当前位置记下来。")
                    )
                } else {
                    List {
                        ForEach(bookmarks) { bookmark in
                            Button {
                                onSelect(bookmark)
                            } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack(spacing: 6) {
                                        Text(bookmark.chapterTitle)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Spacer(minLength: 4)
                                        Text(bookmark.createdAt.formatted(date: .abbreviated, time: .shortened))
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    if !bookmark.snippet.isEmpty {
                                        Text(bookmark.snippet)
                                            .font(.footnote)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(2)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    onDelete(bookmark.id)
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("书签")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}

private struct NovelNotesSheet: View {
    let notes: [NovelNote]
    let onEdit: (NovelNote) -> Void
    let onDelete: (UUID) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if notes.isEmpty {
                    ContentUnavailableView(
                        "还没有划线或笔记",
                        systemImage: "square.and.pencil",
                        description: Text("长按选中文字后，可以高亮或写笔记。")
                    )
                } else {
                    List {
                        ForEach(notes) { note in
                            Button {
                                onEdit(note)
                            } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(note.chapterTitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                    Text("“\(note.quote)”")
                                        .font(.callout)
                                        .foregroundStyle(.primary)
                                        .lineLimit(3)
                                        .multilineTextAlignment(.leading)
                                    if !note.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                        Text(note.note)
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(3)
                                            .multilineTextAlignment(.leading)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    onDelete(note.id)
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("笔记")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}

private struct NovelSearchSheet: View {
    let results: [NovelSearchResult]
    let isSearching: Bool
    let onSearch: (String) -> Void
    let onSelect: (NovelSearchResult) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query: String

    init(
        initialQuery: String,
        results: [NovelSearchResult],
        isSearching: Bool,
        onSearch: @escaping (String) -> Void,
        onSelect: @escaping (NovelSearchResult) -> Void
    ) {
        self.results = results
        self.isSearching = isSearching
        self.onSearch = onSearch
        self.onSelect = onSelect
        _query = State(initialValue: initialQuery)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("输入要搜索的文字", text: $query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .onSubmit {
                            onSearch(query)
                        }
                    if !query.isEmpty {
                        Button {
                            query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 8)

                if isSearching {
                    ProgressView("搜索中…")
                        .padding(24)
                    Spacer()
                } else if results.isEmpty {
                    ContentUnavailableView(
                        "搜索全书",
                        systemImage: "magnifyingglass",
                        description: Text("输入关键词后按回车，结果按章节顺序排列。")
                    )
                } else {
                    List(results) { result in
                        Button {
                            onSelect(result)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(result.chapterTitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                Text(result.snippet)
                                    .font(.body)
                                    .foregroundStyle(.primary)
                                    .lineLimit(3)
                                    .multilineTextAlignment(.leading)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("全文搜索")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}

private struct NoteEditorSheet: View {
    let draft: NoteDraft
    let onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text: String

    init(draft: NoteDraft, onSave: @escaping (String) -> Void) {
        self.draft = draft
        self.onSave = onSave
        _text = State(initialValue: draft.note)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                ScrollView {
                    Text("“\(draft.quote)”")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 130)

                Text(draft.chapterTitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                TextEditor(text: $text)
                    .frame(minHeight: 160)
                    .padding(4)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color(.separator), lineWidth: 0.5)
                    )
            }
            .padding()
            .navigationTitle("笔记")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        onSave(text)
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}