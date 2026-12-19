import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var settings: ReaderSettings
    @EnvironmentObject private var history: ReadingHistoryStore
    @EnvironmentObject private var bookmarks: BookmarkStore
    @EnvironmentObject private var novelLibrary: NovelLibraryStore
    @Environment(\.dismiss) private var dismiss

    @State private var showExporter = false
    @State private var showImporter = false
    @State private var exportDocument: ReaderBackupDocument?
    @State private var backupMessage: String?
    @AppStorage(LiquidGlassPreferences.enabledKey) private var liquidGlassEnabled = true
    @AppStorage(ReadingContinuationPreferences.enabledKey) private var autoResumeEnabled = true

    var body: some View {
        NavigationStack {
            Form {
                NightReadingSettingsSection()

                Section {
                    Toggle("液态玻璃效果", isOn: $liquidGlassEnabled)
                } header: {
                    Text("外观")
                } footer: {
                    Text("开启后使用 iOS 26 的 Liquid Glass，并跟随系统「透明 / 色调」设置；关闭后回退为普通半透明外观。系统导航栏和菜单由系统控制，不受此开关影响。")
                }

                Section {
                    Toggle("打开时自动续读上次进度", isOn: $autoResumeEnabled)
                    Toggle("自动裁剪白边和黑边", isOn: $settings.autoCropEnabled)
                    Toggle("缩放时高质量抗锯齿", isOn: $settings.smoothingEnabled)
                    Toggle("阅读时保持屏幕常亮", isOn: $settings.keepScreenOn)
                    Toggle("双击缩放", isOn: $settings.doubleTapZoomEnabled)
                    Toggle("两指捏合缩放", isOn: $settings.pinchZoomEnabled)
                    Toggle("书签", isOn: $settings.bookmarksEnabled)
                } header: {
                    Text("阅读")
                } footer: {
                    Text("开启自动续读后，打开漫画会直接回到上次阅读的位置；关闭后从头开始，阅读页顶部会显示“继续阅读”按钮供手动跳转。双击缩放和两指缩放可以分别开关；自动裁剪支持白边和黑边（单侧或不同边颜色不同也能识别），裁边和抗锯齿会稍微影响加载速度。")
                }

                Section {
                    Toggle("点击屏幕翻页", isOn: $settings.tapZonesEnabled)
                    Picker("点按左侧", selection: $settings.tapLeftAction) {
                        ForEach(TapPageAction.allCases) { action in
                            Text(action.label).tag(action)
                        }
                    }
                    .disabled(!settings.tapZonesEnabled)
                    Picker("点按右侧", selection: $settings.tapRightAction) {
                        ForEach(TapPageAction.allCases) { action in
                            Text(action.label).tag(action)
                        }
                    }
                    .disabled(!settings.tapZonesEnabled)
                    Toggle("音量键翻页（上=上一页，下=下一页）", isOn: $settings.volumeKeysEnabled)
                    Toggle("拖动进度条实时跳页（翻页模式）", isOn: $settings.liveSliderScrub)
                    Picker("预加载页数", selection: $settings.preloadPages) {
                        ForEach([2, 3, 4, 5], id: \.self) { count in
                            Text("\(count) 页").tag(count)
                        }
                    }
                    Toggle("横屏双页拼页按钮", isOn: $settings.doublePageEnabled)
                    Toggle("纵向连续滚动按钮", isOn: $settings.verticalScrollEnabled)
                } header: {
                    Text("翻页与操作")
                } footer: {
                    Text("点按中间区域会显示/隐藏顶部和底部栏。预加载页数会同时作用于翻页和纵向滚动模式，提前加载当前页前后的页面，页数越大越顺滑、内存占用也越高。音量键翻页默认关闭，开启后会占用音频会话，可能影响同时播放的音乐。")
                }

                Section {
                    Toggle("无缝切到下一卷", isOn: $settings.seamlessNextVolume)
                    Toggle("无缝切到上一卷", isOn: $settings.seamlessPreviousVolume)
                    Toggle("切卷提示震动", isOn: $settings.hapticsEnabled)
                } header: {
                    Text("卷间衔接")
                } footer: {
                    Text("最后一页继续往下一页方向滑进入下一卷并从第 1 页封面开始；第一页继续往上一页方向滑回到上一卷上次读到的页。")
                }

                Section {
                    Toggle("列表显示封面缩略图", isOn: $settings.showListCovers)
                    Toggle("列表显示阅读进度", isOn: $settings.showProgressInList)
                } header: {
                    Text("书库与列表")
                }

                Section {
                    Button {
                        prepareExport()
                        showExporter = true
                    } label: {
                        Label("导出阅读记录备份", systemImage: "square.and.arrow.up")
                    }
                    Button {
                        showImporter = true
                    } label: {
                        Label("从备份恢复阅读记录", systemImage: "square.and.arrow.down")
                    }
                } header: {
                    Text("数据")
                } footer: {
                    Text("备份包含漫画的阅读进度、已读标记和书签，以及小说的阅读进度、书签和划线笔记。恢复时漫画记录会被覆盖；小说记录是合并的，进度保留较新的一条，书签和笔记按 id 去重，不会删掉备份之后新增的内容。")
                }
            }
            .navigationTitle("阅读设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .fileExporter(
                isPresented: $showExporter,
                document: exportDocument,
                contentType: .json,
                defaultFilename: "简易阅读-阅读记录备份"
            ) { result in
                switch result {
                case .success:
                    backupMessage = "备份已导出。"
                case .failure(let error):
                    backupMessage = "导出失败：\(error.localizedDescription)"
                }
            }
            .fileImporter(
                isPresented: $showImporter,
                allowedContentTypes: [.json],
                allowsMultipleSelection: false
            ) { result in
                handleImport(result)
            }
            .alert("提示", isPresented: Binding(
                get: { backupMessage != nil },
                set: { if !$0 { backupMessage = nil } }
            )) {
                Button("好", role: .cancel) { backupMessage = nil }
            } message: {
                Text(backupMessage ?? "")
            }
        }
    }

    private func prepareExport() {
        let backup = ReaderBackup(
            history: history.exportRecords(),
            bookmarks: bookmarks.exportBookmarks(),
            novelProgress: novelLibrary.exportProgress(),
            novelBookmarks: novelLibrary.exportBookmarks(),
            novelNotes: novelLibrary.exportNotes()
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(backup) {
            exportDocument = ReaderBackupDocument(data: data)
        }
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            backupMessage = "恢复失败：\(error.localizedDescription)"
        case .success(let urls):
            guard let url = urls.first else { return }
            let accessing = url.startAccessingSecurityScopedResource()
            defer {
                if accessing {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            do {
                let data = try Data(contentsOf: url)
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601
                let backup = try decoder.decode(ReaderBackup.self, from: data)
                history.replaceAll(backup.history)
                bookmarks.replaceAll(backup.bookmarks)
                let bookmarkCount = backup.bookmarks.values.reduce(0) { $0 + $1.count }
                var message = "已恢复 \(backup.history.count) 条漫画阅读记录和 \(bookmarkCount) 个漫画书签。"

                let novelProgress = backup.novelProgress ?? [:]
                let novelBookmarks = backup.novelBookmarks ?? [:]
                let novelNotes = backup.novelNotes ?? [:]
                if !novelProgress.isEmpty || !novelBookmarks.isEmpty || !novelNotes.isEmpty {
                    novelLibrary.mergeBackup(
                        progress: novelProgress,
                        bookmarks: novelBookmarks,
                        notes: novelNotes
                    )
                    let novelBookmarkCount = novelBookmarks.values.reduce(0) { $0 + $1.count }
                    let novelNoteCount = novelNotes.values.reduce(0) { $0 + $1.count }
                    message += "已合并 \(novelProgress.count) 本小说的进度、\(novelBookmarkCount) 个小说书签和 \(novelNoteCount) 条笔记。"
                } else {
                    message += "备份里没有小说记录，小说数据保持不变。"
                }
                backupMessage = message
            } catch {
                backupMessage = "恢复失败：\(error.localizedDescription)"
            }
        }
    }
}

struct SettingsButton: View {
    var standaloneGlass: Bool = false

    @EnvironmentObject private var settings: ReaderSettings
    @EnvironmentObject private var history: ReadingHistoryStore
    @EnvironmentObject private var bookmarks: BookmarkStore
    @EnvironmentObject private var novelLibrary: NovelLibraryStore
    @State private var showSettings = false

    var body: some View {
        Group {
            if standaloneGlass {
                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.body.weight(.medium))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .liquidGlass(cornerRadius: 19, variant: .clear, fallbackDark: true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("阅读设置")
            } else {
                Button {
                    showSettings = true
                } label: {
                    Label("阅读设置", systemImage: "gearshape")
                }
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environmentObject(settings)
                .environmentObject(history)
                .environmentObject(bookmarks)
                .environmentObject(novelLibrary)
        }
    }
}