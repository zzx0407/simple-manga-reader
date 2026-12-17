import SwiftUI

struct FolderItem: Identifiable, Hashable {
    let url: URL
    let isDirectory: Bool

    var id: URL { url }
    var name: String { url.lastPathComponent }
    var isPDF: Bool { !isDirectory && url.pathExtension.lowercased() == "pdf" }
}

struct FolderView: View {
    let url: URL

    @EnvironmentObject private var history: ReadingHistoryStore
    @State private var items: [FolderItem] = []
    @State private var loadError: String?

    private let progressTint = Color(red: 0.93, green: 0.72, blue: 0.24)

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
                    "这里没有文件夹、ZIP 或 PDF",
                    systemImage: "folder",
                    description: Text("只显示子文件夹、.zip 和 .pdf 文件")
                )
            } else {
                List(items) { item in
                    if item.isDirectory {
                        NavigationLink {
                            FolderView(url: item.url)
                        } label: {
                            Label(item.name, systemImage: "folder.fill")
                        }
                    } else if item.isPDF {
                        NavigationLink {
                            PDFReaderView(pdfURL: item.url)
                        } label: {
                            fileRow(item)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            fileActions(item)
                        }
                        .contextMenu {
                            fileActions(item)
                        }
                    } else {
                        NavigationLink {
                            ZipReaderView(zipURL: item.url)
                        } label: {
                            fileRow(item)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            fileActions(item)
                        }
                        .contextMenu {
                            fileActions(item)
                        }
                    }
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle(url.lastPathComponent.isEmpty ? "漫画" : url.lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                SettingsButton()
            }
        }
        .task(id: url) {
            load()
        }
    }

    @ViewBuilder
    private func fileActions(_ item: FolderItem) -> some View {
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

    private func fileRow(_ item: FolderItem) -> some View {
        HStack(spacing: 12) {
            CoverThumbnail(url: item.url, isPDF: item.isPDF)

            VStack(alignment: .leading, spacing: 5) {
                Text(item.name)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if let record = history.record(for: item.url) {
                    Text("\(record.percent)%")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)

                    ProgressView(value: Double(record.percent), total: 100)
                        .progressViewStyle(.linear)
                        .tint(progressTint)
                } else {
                    Text(item.isPDF ? "PDF" : "ZIP")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 3)
    }

    private func load() {
        do {
            let keys: [URLResourceKey] = [.isDirectoryKey]
            let urls = try FileManager.default.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: keys,
                options: [.skipsHiddenFiles]
            )
            var result: [FolderItem] = []
            for child in urls {
                let values = try? child.resourceValues(forKeys: [.isDirectoryKey])
                let isDir = values?.isDirectory ?? false
                if isDir {
                    result.append(FolderItem(url: child, isDirectory: true))
                } else {
                    let ext = child.pathExtension.lowercased()
                    if ext == "zip" || ext == "pdf" {
                        result.append(FolderItem(url: child, isDirectory: false))
                    }
                }
            }
            result.sort { a, b in
                if a.isDirectory != b.isDirectory {
                    return a.isDirectory && !b.isDirectory
                }
                return a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
            items = result
            loadError = nil
        } catch {
            loadError = error.localizedDescription
            items = []
        }
    }
}

struct CoverThumbnail: View {
    let url: URL
    let isPDF: Bool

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
                    Image(systemName: isPDF ? "doc.richtext" : "book.closed")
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