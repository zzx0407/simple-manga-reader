import Foundation
import Combine
import UIKit
import SwiftUI

enum NovelReadingMode: String, CaseIterable, Identifiable {
    case scroll
    case paged

    var id: String { rawValue }

    var title: String {
        switch self {
        case .scroll: return "上下滚动"
        case .paged: return "左右翻页"
        }
    }

    var icon: String {
        switch self {
        case .scroll: return "arrow.up.arrow.down"
        case .paged: return "book"
        }
    }
}

enum EpubNovelLayoutMode: String, CaseIterable, Identifiable {
    case original
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .original: return "原书排版"
        case .custom: return "自定义排版"
        }
    }

    var shortTitle: String {
        switch self {
        case .original: return "原书"
        case .custom: return "自定义"
        }
    }
}

enum NovelTheme: String, CaseIterable, Identifiable {
    case paper
    case sepia
    case eyeCare
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .paper: return "纸白"
        case .sepia: return "羊皮纸"
        case .eyeCare: return "护眼绿"
        case .dark: return "夜间黑"
        }
    }

    var isDark: Bool { self == .dark }

    var backgroundColor: UIColor {
        switch self {
        case .paper: return UIColor(red: 0.984, green: 0.976, blue: 0.953, alpha: 1)
        case .sepia: return UIColor(red: 0.957, green: 0.906, blue: 0.812, alpha: 1)
        case .eyeCare: return UIColor(red: 0.800, green: 0.910, blue: 0.812, alpha: 1)
        case .dark: return UIColor(red: 0.071, green: 0.071, blue: 0.071, alpha: 1)
        }
    }

    var textColor: UIColor {
        switch self {
        case .paper: return UIColor(red: 0.129, green: 0.129, blue: 0.129, alpha: 1)
        case .sepia: return UIColor(red: 0.294, green: 0.220, blue: 0.149, alpha: 1)
        case .eyeCare: return UIColor(red: 0.133, green: 0.200, blue: 0.149, alpha: 1)
        case .dark: return UIColor(red: 0.855, green: 0.855, blue: 0.855, alpha: 1)
        }
    }

    var hexBackground: String { backgroundColor.novelHexRGB }
    var hexText: String { textColor.novelHexRGB }
    var colorScheme: ColorScheme { isDark ? .dark : .light }
}

enum NovelFontChoice: String, CaseIterable, Identifiable {
    case system
    case serif
    case kai

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "系统默认（黑体）"
        case .serif: return "宋体"
        case .kai: return "楷体"
        }
    }

    var cssFamily: String {
        switch self {
        case .system:
            return "-apple-system, 'PingFang SC', 'Hiragino Sans GB', sans-serif"
        case .serif:
            return "'Songti SC', 'STSong', 'Noto Serif CJK SC', serif"
        case .kai:
            return "'Kaiti SC', 'STKaiti', 'Songti SC', serif"
        }
    }
}

enum NovelTextAlignmentChoice: String, CaseIterable, Identifiable {
    case justify
    case left

    var id: String { rawValue }

    var title: String {
        switch self {
        case .justify: return "两端对齐"
        case .left: return "左对齐"
        }
    }

    var cssValue: String {
        switch self {
        case .justify: return "justify"
        case .left: return "left"
        }
    }
}

enum NovelConversionMode: String, CaseIterable, Identifiable {
    case none
    case simplified
    case traditional

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "不转换"
        case .simplified: return "转简体"
        case .traditional: return "转繁体"
        }
    }
}

struct NovelReplacementRule: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var pattern: String
    var replacement: String
    var isRegex: Bool
    var enabled: Bool

    init(
        id: UUID = UUID(),
        name: String = "",
        pattern: String = "",
        replacement: String = "",
        isRegex: Bool = false,
        enabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.pattern = pattern
        self.replacement = replacement
        self.isRegex = isRegex
        self.enabled = enabled
    }

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? pattern : trimmed
    }
}

struct NovelParseRules: Equatable {
    let useCustomChapterRegex: Bool
    let customChapterRegex: String
    let replacementsEnabled: Bool
    let replacements: [NovelReplacementRule]

    @MainActor
    init(settings: NovelSettingsStore) {
        useCustomChapterRegex = settings.txtUseCustomChapterRule
        customChapterRegex = settings.txtChapterRegex
        replacementsEnabled = settings.replacementRulesEnabled
        replacements = settings.replacementRules
    }

    init(
        useCustomChapterRegex: Bool,
        customChapterRegex: String,
        replacementsEnabled: Bool,
        replacements: [NovelReplacementRule]
    ) {
        self.useCustomChapterRegex = useCustomChapterRegex
        self.customChapterRegex = customChapterRegex
        self.replacementsEnabled = replacementsEnabled
        self.replacements = replacements
    }
}

@MainActor
final class NovelSettingsStore: ObservableObject {
    @Published var readingMode: NovelReadingMode {
        didSet { defaults.set(readingMode.rawValue, forKey: Keys.readingMode) }
    }
    @Published var epubLayoutMode: EpubNovelLayoutMode {
        didSet { defaults.set(epubLayoutMode.rawValue, forKey: Keys.epubLayoutMode) }
    }

    // 自定义排版（TXT 始终使用；EPUB 切到“自定义排版”时使用）
    @Published var fontSize: Double {
        didSet { defaults.set(fontSize, forKey: Keys.fontSize) }
    }
    @Published var lineHeight: Double {
        didSet { defaults.set(lineHeight, forKey: Keys.lineHeight) }
    }
    @Published var paragraphSpacing: Double {
        didSet { defaults.set(paragraphSpacing, forKey: Keys.paragraphSpacing) }
    }
    @Published var pageMargin: Double {
        didSet { defaults.set(pageMargin, forKey: Keys.pageMargin) }
    }
    @Published var fontChoice: NovelFontChoice {
        didSet { defaults.set(fontChoice.rawValue, forKey: Keys.fontChoice) }
    }
    @Published var alignment: NovelTextAlignmentChoice {
        didSet { defaults.set(alignment.rawValue, forKey: Keys.alignment) }
    }
    @Published var firstLineIndent: Bool {
        didSet { defaults.set(firstLineIndent, forKey: Keys.firstLineIndent) }
    }
    @Published var theme: NovelTheme {
        didSet { defaults.set(theme.rawValue, forKey: Keys.theme) }
    }
    @Published var chineseConversion: NovelConversionMode {
        didSet { defaults.set(chineseConversion.rawValue, forKey: Keys.chineseConversion) }
    }

    // 听书
    @Published var ttsRate: Double {
        didSet { defaults.set(ttsRate, forKey: Keys.ttsRate) }
    }
    @Published var ttsVoiceIdentifier: String {
        didSet { defaults.set(ttsVoiceIdentifier, forKey: Keys.ttsVoiceIdentifier) }
    }
    @Published var ttsAutoNextChapter: Bool {
        didSet { defaults.set(ttsAutoNextChapter, forKey: Keys.ttsAutoNextChapter) }
    }

    // TXT 解析
    @Published var txtUseCustomChapterRule: Bool {
        didSet { defaults.set(txtUseCustomChapterRule, forKey: Keys.txtUseCustomChapterRule) }
    }
    @Published var txtChapterRegex: String {
        didSet { defaults.set(txtChapterRegex, forKey: Keys.txtChapterRegex) }
    }
    @Published var replacementRulesEnabled: Bool {
        didSet { defaults.set(replacementRulesEnabled, forKey: Keys.replacementRulesEnabled) }
    }
    @Published var replacementRules: [NovelReplacementRule] {
        didSet {
            if let data = try? JSONEncoder().encode(replacementRules) {
                defaults.set(data, forKey: Keys.replacementRules)
            }
        }
    }

    private let defaults: UserDefaults

    private enum Keys {
        static let prefix = "SimpleMangaReader.novel."
        static let readingMode = prefix + "readingMode"
        static let epubLayoutMode = prefix + "epubLayoutMode"
        static let fontSize = prefix + "fontSize"
        static let lineHeight = prefix + "lineHeight"
        static let paragraphSpacing = prefix + "paragraphSpacing"
        static let pageMargin = prefix + "pageMargin"
        static let fontChoice = prefix + "fontChoice"
        static let alignment = prefix + "alignment"
        static let firstLineIndent = prefix + "firstLineIndent"
        static let theme = prefix + "theme"
        static let chineseConversion = prefix + "chineseConversion"
        static let ttsRate = prefix + "ttsRate"
        static let ttsVoiceIdentifier = prefix + "ttsVoiceIdentifier"
        static let ttsAutoNextChapter = prefix + "ttsAutoNextChapter"
        static let txtUseCustomChapterRule = prefix + "txtUseCustomChapterRule"
        static let txtChapterRegex = prefix + "txtChapterRegex"
        static let replacementRulesEnabled = prefix + "replacementRulesEnabled"
        static let replacementRules = prefix + "replacementRules"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        readingMode = NovelReadingMode(rawValue: defaults.string(forKey: Keys.readingMode) ?? "") ?? .scroll
        epubLayoutMode = EpubNovelLayoutMode(rawValue: defaults.string(forKey: Keys.epubLayoutMode) ?? "") ?? .original
        fontSize = min(max(defaults.object(forKey: Keys.fontSize) as? Double ?? 19, 13), 32)
        lineHeight = min(max(defaults.object(forKey: Keys.lineHeight) as? Double ?? 1.6, 1.2), 2.4)
        paragraphSpacing = min(max(defaults.object(forKey: Keys.paragraphSpacing) as? Double ?? 12, 0), 30)
        pageMargin = min(max(defaults.object(forKey: Keys.pageMargin) as? Double ?? 20, 8), 36)
        fontChoice = NovelFontChoice(rawValue: defaults.string(forKey: Keys.fontChoice) ?? "") ?? .system
        alignment = NovelTextAlignmentChoice(rawValue: defaults.string(forKey: Keys.alignment) ?? "") ?? .justify
        firstLineIndent = defaults.object(forKey: Keys.firstLineIndent) as? Bool ?? true
        theme = NovelTheme(rawValue: defaults.string(forKey: Keys.theme) ?? "") ?? .paper
        chineseConversion = NovelConversionMode(rawValue: defaults.string(forKey: Keys.chineseConversion) ?? "") ?? .none
        ttsRate = min(max(defaults.object(forKey: Keys.ttsRate) as? Double ?? 0.5, 0.1), 1.0)
        ttsVoiceIdentifier = defaults.string(forKey: Keys.ttsVoiceIdentifier) ?? ""
        ttsAutoNextChapter = defaults.object(forKey: Keys.ttsAutoNextChapter) as? Bool ?? true
        txtUseCustomChapterRule = defaults.object(forKey: Keys.txtUseCustomChapterRule) as? Bool ?? false
        txtChapterRegex = defaults.string(forKey: Keys.txtChapterRegex) ?? ""
        replacementRulesEnabled = defaults.object(forKey: Keys.replacementRulesEnabled) as? Bool ?? true
        if let data = defaults.data(forKey: Keys.replacementRules),
           let decoded = try? JSONDecoder().decode([NovelReplacementRule].self, from: data) {
            replacementRules = decoded
        } else {
            replacementRules = []
        }
    }

    var txtRulesSignature: String {
        let rulesPart = replacementRules.map { rule in
            "\(rule.id.uuidString)|\(rule.enabled ? 1 : 0)|\(rule.isRegex ? 1 : 0)|\(rule.pattern)|\(rule.replacement)"
        }.joined(separator: "||")
        return "\(txtUseCustomChapterRule ? 1 : 0)|\(txtChapterRegex)|\(replacementRulesEnabled ? 1 : 0)|\(rulesPart)"
    }

    var formattedTTSSpeed: String {
        String(format: "%.1fx", ttsRate / 0.5)
    }

    func upsertReplacementRule(_ rule: NovelReplacementRule) {
        if let index = replacementRules.firstIndex(where: { $0.id == rule.id }) {
            replacementRules[index] = rule
        } else {
            replacementRules.append(rule)
        }
    }

    func removeReplacementRule(id: UUID) {
        replacementRules.removeAll { $0.id == id }
    }

    func toggleReplacementRule(id: UUID) {
        guard let index = replacementRules.firstIndex(where: { $0.id == id }) else { return }
        replacementRules[index].enabled.toggle()
    }

    func resetAppearance() {
        fontSize = 19
        lineHeight = 1.6
        paragraphSpacing = 12
        pageMargin = 20
        fontChoice = .system
        alignment = .justify
        firstLineIndent = true
        theme = .paper
        chineseConversion = .none
    }
}

extension UIColor {
    var novelHexRGB: String {
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        if getRed(&r, green: &g, blue: &b, alpha: &a) {
            return String(
                format: "#%02X%02X%02X",
                Int((r * 255).rounded()),
                Int((g * 255).rounded()),
                Int((b * 255).rounded())
            )
        }
        if let components = cgColor.components, components.count >= 3 {
            return String(
                format: "#%02X%02X%02X",
                Int((components[0] * 255).rounded()),
                Int((components[1] * 255).rounded()),
                Int((components[2] * 255).rounded())
            )
        }
        return "#000000"
    }
}