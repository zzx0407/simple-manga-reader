import SwiftUI
import UniformTypeIdentifiers

enum AppLibraryMode: String, CaseIterable, Identifiable {
    case manga
    case novel

    var id: String { rawValue }

    var title: String {
        switch self {
        case .manga: return "漫画"
        case .novel: return "小说"
        }
    }
}

struct ContentView: View {
    @StateObject private var store = FolderStore()
    @StateObject private var novelStore = FolderStore(bookmarkKey: "SimpleMangaReader.novelRootBookmark")
    @State private var mode: AppLibraryMode = .manga
    @State private var showFolderPicker = false
    @State private var pickerMode: AppLibraryMode = .manga

    private var errorText: String? {
        switch mode {
        case .manga:
            return store.errorMessage
        case .novel:
            return novelStore.errorMessage
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                modePicker

                Group {
                    switch mode {
                    case .manga:
                        if let root = store.rootURL {
                            FolderView(url: root)
                        } else {
                            mangaEmptyState
                        }
                    case .novel:
                        if let root = novelStore.rootURL {
                            NovelFolderView(url: root)
                        } else {
                            novelEmptyState
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if mode == .manga {
                        SettingsButton()
                    } else {
                        NovelSettingsButton()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        pickFolder(for: mode)
                    } label: {
                        Label(mode == .manga ? "选择文件夹" : "选择小说文件夹", systemImage: "folder.badge.plus")
                    }
                }
            }
        }
        .fileImporter(
            isPresented: $showFolderPicker,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    switch pickerMode {
                    case .manga:
                        store.adopt(url)
                    case .novel:
                        novelStore.adopt(url)
                    }
                }
            case .failure(let error):
                switch pickerMode {
                case .manga:
                    store.errorMessage = error.localizedDescription
                case .novel:
                    novelStore.errorMessage = error.localizedDescription
                }
            }
        }
        .alert("出错了", isPresented: Binding(
            get: { errorText != nil },
            set: { newValue in
                if !newValue {
                    store.errorMessage = nil
                    novelStore.errorMessage = nil
                }
            }
        )) {
            Button("好", role: .cancel) {
                store.errorMessage = nil
                novelStore.errorMessage = nil
            }
        } message: {
            Text(errorText ?? "")
        }
    }

    private var modePicker: some View {
        Picker("内容类型", selection: $mode) {
            ForEach(AppLibraryMode.allCases) { item in
                Text(item.title).tag(item)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color(.systemGroupedBackground))
    }

    private var mangaEmptyState: some View {
        ContentUnavailableView {
            Label("还没有选择漫画文件夹", systemImage: "folder")
        } description: {
            Text("选择一个存放 ZIP / PDF / EPUB / 图片文件夹漫画的文件夹，之后会按原来的目录结构浏览。")
        } actions: {
            Button("选择文件夹") {
                pickFolder(for: .manga)
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var novelEmptyState: some View {
        ContentUnavailableView {
            Label("还没有选择小说文件夹", systemImage: "books.vertical")
        } description: {
            Text("选择一个存放 TXT / EPUB 小说的文件夹，支持按子文件夹整理。")
        } actions: {
            Button("选择小说文件夹") {
                pickFolder(for: .novel)
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private func pickFolder(for target: AppLibraryMode) {
        pickerMode = target
        showFolderPicker = true
    }
}