import SwiftUI

enum FolderItemKind: Hashable {
    case directory
    case archive
    case pdf
    case epub
    case imageFolder

    var typeLabel: String {
        switch self {
        case .directory: return "文件夹"
        case .archive: return "ZIP"
        case .pdf: return "PDF"
        case .epub: return "EPUB"
        case .imageFolder: return "图片文件夹"
        }
    }

    var placeholderIcon: String {
        switch self {
        case .directory: return "folder.fill"
        case .archive: return "book.closed"
        case .pdf: return "doc.richtext"
        case .epub: return "book"
        case .imageFolder: return "photo.on.rectangle"
        }
    }
}

struct FolderItem: Identifiable, Hashable {
    let url: URL
    let kind: FolderItemKind

    var id: URL { url }
    var name: String { url.lastPathComponent }
    var isDirectory: Bool { kind == .directory }
    var isReadable: Bool { kind != .directory }
}

enum FolderListFilter: String, CaseIterable, Identifiable {
    case all
    case unread
    case reading
    case read

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "全部"
        case .unread: return "未读"
        case .reading: return "在读"
        case .read: return "已读"
        }
    }
}

struct ReaderDestination: Identifiable, Hashable {
    let id = UUID()
    let volumes: [URL]
    let startIndex: Int
    let resumeAtSaved: Bool
}

struct FolderView: View {
    let url: URL

    @EnvironmentObject private var settings: ReaderSettings
    @EnvironmentObject private var history: ReadingHistoryStore
    @EnvironmentObject private var covers: CoverStore
    @AppStorage(ReadingContinuationPreferences.enabledKey) private var autoResumeEnabled = true

    @State private var items: [FolderItem] = []
    @State private var loadError: String?
    @State private var filter: FolderListFilter = .all
    @State private var searchText = ""
    @State private var isSelecting = false
    @State private var selectedURLs: Set<URL> = []
    @State private var resumeDestination: ReaderDestination?

    private let progressTint = Color(red: 0.93, green: 0.72, blue: 0.24)

    private var volumeURLs: [URL] {
        items.filter { $0.isReadable }.map { $0.url }
    }

    private var filteredItems: [FolderItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return items.filter { item in
            if !query.isEmpty {
                guard item.name.lowercased().contains(query) else { return false }
            }

            if item.isDirectory {
                return filter == .all
            }

            let record = history.record(for: item.url)
            let isRead = (record?.markedRead ?? false) || ((record?.percent ?? 0) >= 100)
            switch filter {
            case .all:
                return true
            case .unread:
                return record == nil
            case .reading:
                return record != nil && !isRead
            case .read:
                return isRead
            }
        }
    }

    private var visibleItems: [FolderItem] {
        let base = filteredItems
        if isSelecting {
            return base.filter { $0.isReadable }
        }
        return base
    }

    var body: some View {
        Group {
            if let loadError {
                ContentUnavailableView(
                    "读取失败",
                    systemImage: "exclamationmark.triangle",
                    description: Text(loadError)
                )
            } else if items.isEmpty {
                ContentUnavailableView(
                    "这里没有可阅读的漫画",
                    systemImage: "folder",
                    description: Text("支持子文件夹、ZIP/CBZ、PDF、EPUB 和图片文件夹")
                )
            } else {
                VStack(spacing: 0) {
                    Picker("筛选", selection: $filter) {
                        ForEach(FolderListFilter.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)

                    if visibleItems.isEmpty {
                        ContentUnavailableView(
                            "没有符合条件的漫画",
                            systemImage: "magnifyingglass",
                            description: Text(filter == .all ? "换个关键词试试" : "换个筛选条件试试")
                        )
                        .frame(maxHeight: .infinity)
                    } else {
                        listContent
                    }
                }
            }
        }
        .navigationTitle(url.lastPathComponent.isEmpty ? "漫画" : url.lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(
            text: $searchText,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "搜索名称"
        )
        .navigationDestination(item: $resumeDestination) { destination in
            VolumeReaderView(
                volumes: destination.volumes,
                startIndex: destination.startIndex,
                resumeAtSaved: destination.resumeAtSaved
            )
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if isSelecting {
                    Button("完成") {
                        finishSelection()
                    }
                } else if items.contains(where: { $0.isReadable }) {
                    Button("选择") {
                        startSelection()
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if isSelecting {
                selectionBar
            }
        }
        .task(id: url) {
            await load()
        }
    }

    private var listContent: some View {
        List {
            ForEach(visibleItems) { item in
                if item.isDirectory {
                    NavigationLink {
                        FolderView(url: item.url)
                    } label: {
                        Label(item.name, systemImage: "folder.fill")
                    }
                } else if isSelecting {
                    Button {
                        toggleSelection(item.url)
                    } label: {
                        fileRow(item, showSelectionMark: true)
                    }
                    .buttonStyle(.plain)
                } else {
                    NavigationLink {
                        VolumeReaderView(
                            volumes: volumeURLs,
                            startIndex: volumeURLs.firstIndex(of: item.url) ?? 0,
                            resumeAtSaved: autoResumeEnabled && history.hasResumableProgress(for: item.url)
                        )
                    } label: {
                        fileRow(item, showSelectionMark: false)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        fileActions(item)
                    }
                    .contextMenu {
                        fileActions(item)
                    }
                }
            }
        }
        .listStyle(.plain)
    }

    private var selectionBar: some View {
        HStack(spacing: 10) {
            Text("已选 \(selectedURLs.count)")
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Button("标记已读") {
                markSelected(asRead: true)
            }
            .buttonStyle(.borderedProminent)
            .tint(.green)
            .controlSize(.small)
            .disabled(selectedURLs.isEmpty)

            Button("取消标记已读") {
                markSelected(asRead: false)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(selectedURLs.isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .liquidGlass(cornerRadius: 20)
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
    }

    @ViewBuilder
    private func fileActions(_ item: FolderItem) -> some View {
        if history.hasResumableProgress(for: item.url) {
            if autoResumeEnabled {
                Button {
                    startReadingFromBeginning(item)
                } label: {
                    Label("从头开始阅读", systemImage: "arrow.counterclockwise")
                }
            } else {
                Button {
                    resumeReading(item)
                } label: {
                    Label("继续阅读", systemImage: "play.circle")
                }
                .tint(.blue)
            }
        }

        if history.isMarkedRead(item.url) {
            Button {
                history.unmarkRead(url: item.url)
            } label: {
                Label("取消标记已读", systemImage: "arrow.uturn.backward.circle")
            }
            .tint(.gray)
        } else {
            Button {
                history.markRead(url: item.url)
            } label: {
                Label("标记已读", systemImage: "checkmark.circle")
            }
            .tint(.green)
        }
    }

    private func fileRow(_ item: FolderItem, showSelectionMark: Bool) -> some View {
        HStack(spacing: 12) {
            if showSelectionMark {
                Image(systemName: selectedURLs.contains(item.url) ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selectedURLs.contains(item.url) ? Color.accentColor : Color.secondary)
            }

            if settings.showListCovers {
                CoverThumbnail(url: item.url, kind: item.kind)
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(item.name)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if settings.showProgressInList, let record = history.record(for: item.url) {
                    Text("\(record.percent)%")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)

                    ProgressView(value: Double(record.percent), total: 100)
                        .progressViewStyle(.linear)
                        .tint(progressTint)
                } else {
                    Text(item.kind.typeLabel)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
    }

    // MARK: - 选择与批量操作

    private func startSelection() {
        selectedURLs.removeAll()
        isSelecting = true
    }

    private func finishSelection() {
        isSelecting = false
        selectedURLs.removeAll()
    }

    private func toggleSelection(_ target: URL) {
        if selectedURLs.contains(target) {
            selectedURLs.remove(target)
        } else {
            selectedURLs.insert(target)
        }
    }

    private func markSelected(asRead read: Bool) {
        let targets = selectedURLs
        for target in targets {
            if read {
                history.markRead(url: target)
            } else {
                history.unmarkRead(url: target)
            }
        }
        selectedURLs.removeAll()
    }

    private func resumeReading(_ item: FolderItem) {
        guard let index = volumeURLs.firstIndex(of: item.url) else { return }
        resumeDestination = ReaderDestination(
            volumes: volumeURLs,
            startIndex: index,
            resumeAtSaved: true
        )
    }

    private func startReadingFromBeginning(_ item: FolderItem) {
        guard let index = volumeURLs.firstIndex(of: item.url) else { return }
        resumeDestination = ReaderDestination(
            volumes: volumeURLs,
            startIndex: index,
            resumeAtSaved: false
        )
    }

    // MARK: - 读取目录

    /// 目录枚举和子文件夹探测放到后台线程，避免网盘或大目录卡住界面。
    private func load() async {
        isSelecting = false
        selectedURLs.removeAll()
        searchText = ""
        filter = .all

        let folder = url
        let scanTask = Task.detached(priority: .userInitiated) { () -> (items: [FolderItem], error: String?) in
            func directImageExists(in subfolder: URL) -> Bool {
                let children = (try? FileManager.default.contentsOfDirectory(
                    at: subfolder,
                    includingPropertiesForKeys: [.isDirectoryKey],
                    options: [.skipsHiddenFiles]
                )) ?? []
                for child in children {
                    if Task.isCancelled { return false }
                    if MangaFileOrder.isJunk(relativePath: child.lastPathComponent) { continue }
                    let isDir = (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                    if isDir { continue }
                    let ext = child.pathExtension.lowercased()
                    if MangaFileOrder.imageExtensions.contains(ext) {
                        return true
                    }
                }
                return false
            }

            do {
                let keys: [URLResourceKey] = [.isDirectoryKey]
                let urls = try FileManager.default.contentsOfDirectory(
                    at: folder,
                    includingPropertiesForKeys: keys,
                    options: [.skipsHiddenFiles]
                )
                var result: [FolderItem] = []
                for child in urls {
                    if Task.isCancelled { return ([], nil) }
                    let values = try? child.resourceValues(forKeys: [.isDirectoryKey])
                    let isDir = values?.isDirectory ?? false
                    if isDir {
                        let hasDirectImage = directImageExists(in: child)
                        result.append(FolderItem(url: child, kind: hasDirectImage ? .imageFolder : .directory))
                    } else {
                        let ext = child.pathExtension.lowercased()
                        if ext == "zip" || ext == "cbz" {
                            result.append(FolderItem(url: child, kind: .archive))
                        } else if ext == "pdf" {
                            result.append(FolderItem(url: child, kind: .pdf))
                        } else if ext == "epub" {
                            result.append(FolderItem(url: child, kind: .epub))
                        }
                    }
                }
                result.sort { a, b in
                    if a.isDirectory != b.isDirectory {
                        return a.isDirectory && !b.isDirectory
                    }
                    return a.name.localizedStandardCompare(b.name) == .orderedAscending
                }
                return (result, nil)
            } catch {
                return ([], error.localizedDescription)
            }
        }
        let scanned = await withTaskCancellationHandler {
            await scanTask.value
        } onCancel: {
            scanTask.cancel()
        }

        guard !Task.isCancelled else { return }
        items = scanned.items
        loadError = scanned.error
    }
}

struct CoverThumbnail: View {
    let url: URL
    let kind: FolderItemKind

    @EnvironmentObject private var covers: CoverStore

    var body: some View {
        Group {
            if let image = covers.image(for: url) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Color(.secondarySystemFill)
                    Image(systemName: kind.placeholderIcon)
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: 46, height: 62)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .onAppear {
            covers.loadCover(for: url)
        }
    }
}