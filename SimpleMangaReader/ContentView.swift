import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var store = FolderStore()
    @State private var showFolderPicker = false

    var body: some View {
        NavigationStack {
            Group {
                if let root = store.rootURL {
                    FolderView(url: root)
                } else {
                    ContentUnavailableView {
                        Label("还没有选择漫画文件夹", systemImage: "folder")
                    } description: {
                        Text("选择一个存放 ZIP / PDF / EPUB / 图片文件夹漫画的文件夹，之后会按原来的目录结构浏览。")
                    } actions: {
                        Button("选择文件夹") {
                            showFolderPicker = true
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    SettingsButton()
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showFolderPicker = true
                    } label: {
                        Label("选择文件夹", systemImage: "folder.badge.plus")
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
                    store.adopt(url)
                }
            case .failure(let error):
                store.errorMessage = error.localizedDescription
            }
        }
        .alert("出错了", isPresented: Binding(
            get: { store.errorMessage != nil },
            set: { if !$0 { store.errorMessage = nil } }
        )) {
            Button("好", role: .cancel) { store.errorMessage = nil }
        } message: {
            Text(store.errorMessage ?? "")
        }
    }
}