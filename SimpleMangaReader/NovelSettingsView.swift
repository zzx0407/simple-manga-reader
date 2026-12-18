import SwiftUI
import UIKit
import AVFoundation

struct NovelSettingsView: View {
    @EnvironmentObject private var settings: NovelSettingsStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var previewVoice = NovelTTSController()
    @State private var showVoiceDownloadHelp = false
    @AppStorage(LiquidGlassPreferences.enabledKey) private var liquidGlassEnabled = true
    @AppStorage(ReadingContinuationPreferences.enabledKey) private var autoResumeEnabled = true

    private var chineseVoices: [AVSpeechSynthesisVoice] {
        NovelTTSController.chineseVoices()
    }

    private var currentVoiceDescription: String {
        guard let voice = NovelTTSController.voice(for: settings.ttsVoiceIdentifier) else {
            return "没有检测到中文语音"
        }
        return NovelTTSController.voiceLabel(for: voice)
    }

    private var customRegexTrimmed: String {
        settings.txtChapterRegex.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var fontSizeBinding: Binding<Int> {
        Binding(
            get: { Int(settings.fontSize.rounded()) },
            set: { settings.fontSize = Double(min(max($0, 13), 32)) }
        )
    }

    private var lineHeightTenthsBinding: Binding<Int> {
        Binding(
            get: { Int((settings.lineHeight * 10).rounded()) },
            set: { settings.lineHeight = Double(min(max($0, 12), 24)) / 10.0 }
        )
    }

    private var paragraphSpacingBinding: Binding<Int> {
        Binding(
            get: { Int(settings.paragraphSpacing.rounded()) },
            set: { settings.paragraphSpacing = Double(min(max($0, 0), 30)) }
        )
    }

    private var pageMarginBinding: Binding<Int> {
        Binding(
            get: { Int(settings.pageMargin.rounded()) },
            set: { settings.pageMargin = Double(min(max($0, 8), 36)) }
        )
    }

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
                    Picker("翻页方式", selection: $settings.readingMode) {
                        ForEach(NovelReadingMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    Picker("EPUB 排版", selection: $settings.epubLayoutMode) {
                        ForEach(EpubNovelLayoutMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("阅读方式")
                } footer: {
                    Text("开启自动续读后，打开小说会直接回到上次阅读的位置；关闭后从头开始。与漫画设置共用同一个开关。“原书排版”保留 EPUB 自带的 CSS、字号、配色和版式；“自定义排版”使用下面的字体、字号、间距和主题。两种模式切换时自定义参数会保留。")
                }

                Section {
                    Stepper("字号：\(Int(settings.fontSize)) px", value: fontSizeBinding, in: 13...32, step: 1)
                    Stepper(
                        "行距：\(String(format: "%.1f", Double(lineHeightTenthsBinding.wrappedValue) / 10.0))",
                        value: lineHeightTenthsBinding,
                        in: 12...24,
                        step: 1
                    )
                    Stepper("段距：\(Int(settings.paragraphSpacing)) pt", value: paragraphSpacingBinding, in: 0...30, step: 2)
                    Stepper("页边距：\(Int(settings.pageMargin)) px", value: pageMarginBinding, in: 8...36, step: 2)
                    Picker("字体", selection: $settings.fontChoice) {
                        ForEach(NovelFontChoice.allCases) { font in
                            Text(font.title).tag(font)
                        }
                    }
                    Picker("对齐方式", selection: $settings.alignment) {
                        ForEach(NovelTextAlignmentChoice.allCases) { choice in
                            Text(choice.title).tag(choice)
                        }
                    }
                    .pickerStyle(.segmented)
                    Toggle("首行缩进", isOn: $settings.firstLineIndent)
                    Picker("主题", selection: $settings.theme) {
                        ForEach(NovelTheme.allCases) { theme in
                            Text(theme.title).tag(theme)
                        }
                    }
                    Picker("简繁转换", selection: $settings.chineseConversion) {
                        ForEach(NovelConversionMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                } header: {
                    Text("自定义排版")
                } footer: {
                    Text("TXT 会直接使用这些设置；EPUB 需要切到“自定义排版”才会应用字体、主题和简繁转换。原书排版下保留原书文字。")
                }

                Section {
                    Toggle("使用自定义分章正则", isOn: $settings.txtUseCustomChapterRule)
                    TextField("例如 ^第[0-9一二三四五六七八九十]+[章回节].*$", text: $settings.txtChapterRegex)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .disabled(!settings.txtUseCustomChapterRule)
                    if settings.txtUseCustomChapterRule && !customRegexTrimmed.isEmpty && !NovelTextUtilities.isValidRegex(customRegexTrimmed) {
                        Text("正则表达式无效，将回退到内置分章规则")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                } header: {
                    Text("TXT 章节识别")
                } footer: {
                    Text("默认会识别“第 X 章 / 节 / 回 / 卷 / 序章 / 楔子 / 番外”等标题行；自定义规则会逐行匹配。修改后重新打开 TXT 生效。")
                }

                Section {
                    Toggle("启用替换净化", isOn: $settings.replacementRulesEnabled)
                    NavigationLink {
                        NovelReplacementRulesView()
                    } label: {
                        HStack {
                            Text("替换规则")
                            Spacer()
                            Text("\(settings.replacementRules.count) 条")
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("TXT 替换净化")
                } footer: {
                    Text("在加载 TXT 时先把匹配到的广告、错字等替换或删除。支持纯文本和正则表达式，修改后重新打开 TXT 生效。")
                }

                Section {
                    Picker("语速", selection: $settings.ttsRate) {
                        Text("慢（0.8x）").tag(0.38)
                        Text("正常（1.0x）").tag(0.5)
                        Text("稍快（1.2x）").tag(0.6)
                        Text("快（1.4x）").tag(0.7)
                        Text("很快（1.6x）").tag(0.8)
                    }
                    Picker("朗读语音", selection: $settings.ttsVoiceIdentifier) {
                        Text("自动选择最佳语音").tag("")
                        ForEach(chineseVoices, id: \.identifier) { voice in
                            Text(NovelTTSController.voiceLabel(for: voice)).tag(voice.identifier)
                        }
                    }
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("当前使用")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(currentVoiceDescription)
                                .font(.subheadline)
                                .lineLimit(2)
                        }
                        Spacer()
                        Button("试听") {
                            previewVoice.speak(
                                text: "风从山坡上吹下来，带着松脂和烤栗子的香气。这是当前朗读语音的试听。",
                                rate: settings.ttsRate,
                                voiceIdentifier: settings.ttsVoiceIdentifier
                            )
                        }
                    }
                    Button {
                        showVoiceDownloadHelp = true
                    } label: {
                        Label("下载系统增强语音", systemImage: "arrow.down.circle")
                    }
                    Toggle("听完一章自动连读下一章", isOn: $settings.ttsAutoNextChapter)
                } header: {
                    Text("听书")
                } footer: {
                    Text("自动模式会优先使用已安装的最高音质中文语音（高级 > 增强 > 基础）。增强/高级语音要在系统「设置 → 辅助功能 → 朗读内容 → 声音 → 中文」里点云朵下载，下载后回到这里就能选中或自动使用。语速修改在下次开始朗读时生效。")
                }

                Section {
                    Button("恢复默认外观") {
                        settings.resetAppearance()
                    }
                }
            }
            .navigationTitle("小说阅读设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .onDisappear {
                previewVoice.stop(resetTimer: true)
            }
            .alert("下载系统增强语音", isPresented: $showVoiceDownloadHelp) {
                Button("知道了", role: .cancel) {}
            } message: {
                Text("iOS 不允许 App 直接跳到朗读语音页面。请手动打开：设置 → 辅助功能 → 朗读内容 → 声音 → 中文，点语音右侧的云朵图标下载。下载完成后回到这里，就能手动选中或自动使用。")
            }
        }
    }
}

struct NovelSettingsButton: View {
    @EnvironmentObject private var settings: NovelSettingsStore
    @State private var showSettings = false

    var body: some View {
        Button {
            showSettings = true
        } label: {
            Label("小说阅读设置", systemImage: "gearshape")
        }
        .sheet(isPresented: $showSettings) {
            NovelSettingsView()
                .environmentObject(settings)
        }
    }
}

struct NovelReplacementRulesView: View {
    @EnvironmentObject private var settings: NovelSettingsStore
    @State private var editorItem: RuleEditorItem?

    private struct RuleEditorItem: Identifiable {
        let id = UUID()
        let rule: NovelReplacementRule?
    }

    var body: some View {
        List {
            if settings.replacementRules.isEmpty {
                Text("还没有替换规则。点右上角 + 新建，比如把“求收藏”“最新章节”之类删掉。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach($settings.replacementRules) { $rule in
                HStack(alignment: .center, spacing: 12) {
                    Button {
                        editorItem = RuleEditorItem(rule: rule)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(rule.displayName)
                                .foregroundStyle(.primary)
                            Text("\(rule.isRegex ? "正则" : "纯文本") · \(rule.replacement.isEmpty ? "删除" : "替换为“\(rule.replacement)”")")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Toggle("", isOn: $rule.enabled)
                        .labelsHidden()
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive) {
                        settings.removeReplacementRule(id: rule.id)
                    } label: {
                        Label("删除", systemImage: "trash")
                    }
                }
            }
        }
        .navigationTitle("替换规则")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    editorItem = RuleEditorItem(rule: nil)
                } label: {
                    Label("新建规则", systemImage: "plus")
                }
            }
        }
        .sheet(item: $editorItem) { item in
            NovelReplacementRuleEditor(rule: item.rule) { saved in
                settings.upsertReplacementRule(saved)
            }
        }
    }
}

private struct NovelReplacementRuleEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: NovelReplacementRule
    let onSave: (NovelReplacementRule) -> Void

    init(rule: NovelReplacementRule?, onSave: @escaping (NovelReplacementRule) -> Void) {
        _draft = State(initialValue: rule ?? NovelReplacementRule())
        self.onSave = onSave
    }

    private var patternTrimmed: String {
        draft.pattern.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var regexValid: Bool {
        !draft.isRegex || NovelTextUtilities.isValidRegex(draft.pattern)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("规则") {
                    TextField("名称（可选）", text: $draft.name)
                    TextField("要查找的文字", text: $draft.pattern)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("替换为（留空表示删除）", text: $draft.replacement)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Toggle("使用正则表达式", isOn: $draft.isRegex)
                    Toggle("启用这条规则", isOn: $draft.enabled)
                }
                if draft.isRegex && !patternTrimmed.isEmpty && !NovelTextUtilities.isValidRegex(patternTrimmed) {
                    Section {
                        Text("正则表达式无效")
                            .foregroundStyle(.red)
                    }
                }
                Section {
                    Text(draft.isRegex ? "正则替换里可以用 $1、$2 引用捕获组。" : "纯文本匹配会替换所有出现的文字。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("替换规则")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        onSave(draft)
                        dismiss()
                    }
                    .disabled(patternTrimmed.isEmpty || !regexValid)
                }
            }
        }
    }
}