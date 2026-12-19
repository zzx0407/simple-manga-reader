import SwiftUI

enum NovelFolderKind: Hashable {
    case directory
    case txt
    case epub

    var typeLabel: String {
        switch self {
        case .directory: return "文件夹"
        case .txt: return "TXT"
        case .epub: return "EPUB"
        }
    }

    var icon: String {
        switch self {
        case .directory: return "folder.fill"
        case .txt: return "doc.text"
        case .epub: return "book.closed"
        }
    }
}

struct NovelFolderItem: Identifiable, Hashable {
    let url: URL
    let kind: NovelFolderKind

    var id: URL { url }
    var name: String { url.lastPathComponent }
    var isDirectory: Bool { kind == .directory }
}

struct NovelFolderView: View {
    let url: URL

    @EnvironmentObject private var library: NovelLibraryStore
    @State private var items: [NovelFolderItem] = []
    @State private var loadError: String?
    @State private var searchText = ""

    private let progressTint = Color(red: 0.93, green: 0.72, blue: 0.24)

    private var filteredItems: [NovelFolderItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return items }
        return items.filter { $0.name.lowercased().contains(query) }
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
                    "这里没有小说",
                    systemImage: "books.vertical",
                    description: Text("支持子文件夹、TXT 和 EPUB 文件")
                )
            } else if filteredItems.isEmpty {
                ContentUnavailableView(
                    "没有找到小说",
                    systemImage: "magnifyingglass",
                    description: Text("换个关键词试试")
                )
            } else {
                List {
                    ForEach(filteredItems) { item in
                        if item.isDirectory {
                            NavigationLink {
                                NovelFolderView(url: item.url)
                            } label: {
                                Label(item.name, systemImage: "folder.fill")
                            }
                        } else {
                            NavigationLink {
                                NovelReaderView(url: item.url)
                            } label: {
                                novelRow(item)
                            }
                            .contextMenu {
                                if library.progress(for: item.url) != nil {
                                    Button(role: .destructive) {
                                        library.resetProgress(for: item.url)
                                    } label: {
                                        Label("从头开始阅读", systemImage: "arrow.counterclockwise")
                                    }
                                }
                            }
                        }
                    }
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle(url.lastPathComponent.isEmpty ? "小说" : url.lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(
            text: $searchText,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "搜索小说"
        )
        .task(id: url) {
            await load()
        }
    }

    private func novelRow(_ item: NovelFolderItem) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color(.secondarySystemFill))
                Image(systemName: item.kind.icon)
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            .frame(width: 38, height: 50)

            VStack(alignment: .leading, spacing: 5) {
                Text(item.name)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if let progress = library.progress(for: item.url) {
                    HStack(spacing: 5) {
                        Text(item.kind.typeLabel)
                        Text("·")
                        Text("已读 \(progress.percent)%")
                            .monospacedDigit()
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                    ProgressView(value: Double(progress.percent), total: 100)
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

    /// 目录枚举放到后台线程，避免网盘或大目录卡住界面。
    private func load() async {
        searchText = ""
        let folder = url
        let scanTask = Task.detached(priority: .userInitiated) { () -> (items: [NovelFolderItem], error: String?) in
            do {
                let urls = try FileManager.default.contentsOfDirectory(
                    at: folder,
                    includingPropertiesForKeys: [.isDirectoryKey],
                    options: [.skipsHiddenFiles]
                )
                var result: [NovelFolderItem] = []
                for child in urls {
                    if Task.isCancelled { return ([], nil) }
                    let isDir = (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                    if isDir {
                        result.append(NovelFolderItem(url: child, kind: .directory))
                        continue
                    }
                    let ext = child.pathExtension.lowercased()
                    if ext == "txt" {
                        result.append(NovelFolderItem(url: child, kind: .txt))
                    } else if ext == "epub" {
                        result.append(NovelFolderItem(url: child, kind: .epub))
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