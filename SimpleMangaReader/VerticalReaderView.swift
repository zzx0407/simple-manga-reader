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

    @State private var currentPage: Int
    @State private var showBookmarks = false
    @State private var pageMidYs: [Int: CGFloat] = [:]
    @State private var jumpTarget: Int?
    @State private var didInitialScroll = false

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
        GeometryReader { geometry in
            let screenScale = UIScreen.main.scale
            let viewport = CGSize(
                width: max(geometry.size.width * screenScale, 1),
                height: max(geometry.size.height * screenScale, 1)
            )
            ZStack {
                Color.black.ignoresSafeArea()

                if source.pageCount > 0 {
                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: false) {
                            LazyVStack(spacing: 0) {
                                ForEach(0..<source.pageCount, id: \.self) { page in
                                    VerticalPageImage(
                                        source: source,
                                        index: page,
                                        autoCrop: settings.autoCropEnabled,
                                        smoothing: settings.smoothingEnabled,
                                        viewport: viewport
                                    )
                                    .id(page)
                                    .background(
                                        GeometryReader { pageGeometry in
                                            Color.clear.preference(
                                                key: PageMidYPreferenceKey.self,
                                                value: [page: pageGeometry.frame(in: .named("verticalReader")).midY]
                                            )
                                        }
                                    )
                                }
                            }
                        }
                        .coordinateSpace(name: "verticalReader")
                        .onPreferenceChange(PageMidYPreferenceKey.self) { mids in
                            pageMidYs = mids
                            updateCurrentPage(centerY: geometry.size.height / 2)
                        }
                        .onAppear {
                            let target = currentPage
                            DispatchQueue.main.async {
                                proxy.scrollTo(target, anchor: .top)
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                                    didInitialScroll = true
                                }
                            }
                        }
                        .onChange(of: jumpTarget) { _, newValue in
                            guard let page = newValue else { return }
                            withAnimation(.easeInOut(duration: 0.25)) {
                                proxy.scrollTo(page, anchor: .top)
                            }
                            jumpTarget = nil
                        }
                        .simultaneousGesture(
                            TapGesture().onEnded {
                                controlsHidden.toggle()
                            }
                        )
                    }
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
                }
            }
        }
        .background(Color.black)
        .toolbar(controlsHidden ? .hidden : .visible, for: .navigationBar)
        .statusBarHidden(controlsHidden)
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

    private var bottomBar: some View {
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

            Text("\(currentPage + 1) / \(source.pageCount)")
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
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(.black.opacity(0.6), in: Capsule())
        .padding(.bottom, 16)
    }

    private func updateCurrentPage(centerY: CGFloat) {
        guard didInitialScroll else { return }
        guard !pageMidYs.isEmpty else { return }
        guard let closest = pageMidYs.min(by: { abs($0.value - centerY) < abs($1.value - centerY) })?.key else { return }
        let clamped = min(max(closest, 0), max(source.pageCount - 1, 0))
        if clamped != currentPage {
            currentPage = clamped
        }
    }
}

private struct PageMidYPreferenceKey: PreferenceKey {
    static var defaultValue: [Int: CGFloat] = [:]
    static func reduce(value: inout [Int: CGFloat], nextValue: () -> [Int: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private struct VerticalPageImage: View {
    let source: PageSource
    let index: Int
    let autoCrop: Bool
    let smoothing: Bool
    let viewport: CGSize

    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity)
            } else if failed {
                Color.black
                    .frame(maxWidth: .infinity)
                    .frame(height: 480)
            } else {
                ZStack {
                    Color.black
                    ProgressView().tint(.white)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 480)
            }
        }
        .task(id: "\(index)-\(autoCrop)-\(smoothing)-\(Int(viewport.width))x\(Int(viewport.height))") {
            if image != nil { return }
            failed = false
            let loaded = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                PageRenderer.render(
                    source: source,
                    index: index,
                    autoCrop: autoCrop,
                    smoothing: smoothing,
                    viewport: viewport
                )
            }.value
            if let loaded {
                image = loaded
            } else {
                failed = true
            }
        }
    }
}