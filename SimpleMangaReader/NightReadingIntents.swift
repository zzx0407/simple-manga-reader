import AppIntents
import Foundation

/// 快捷指令：切换夜间阅读开关。
struct ToggleNightReadingIntent: AppIntent {
    static let title: LocalizedStringResource = "切换夜间阅读"
    static let description = IntentDescription("开启或关闭「简易阅读」的夜间阅读画面，漫画和小说共用。")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let isOn = await MainActor.run { NightReadingStore.shared.toggle() }
        return .result(dialog: isOn ? "夜间阅读已开启" : "夜间阅读已关闭")
    }
}

/// 快捷指令：开启夜间阅读。
struct EnableNightReadingIntent: AppIntent {
    static let title: LocalizedStringResource = "开启夜间阅读"
    static let description = IntentDescription("开启「简易阅读」的夜间阅读画面。")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        await MainActor.run { NightReadingStore.shared.setEnabled(true) }
        return .result(dialog: "夜间阅读已开启")
    }
}

/// 快捷指令：关闭夜间阅读。
struct DisableNightReadingIntent: AppIntent {
    static let title: LocalizedStringResource = "关闭夜间阅读"
    static let description = IntentDescription("关闭「简易阅读」的夜间阅读画面。")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        await MainActor.run { NightReadingStore.shared.setEnabled(false) }
        return .result(dialog: "夜间阅读已关闭")
    }
}

/// 把上面几个动作注册到系统「快捷指令」App，安装后即可搜索到「简易阅读」。
struct SimpleMangaReaderAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ToggleNightReadingIntent(),
            phrases: [
                "在\(.applicationName)里切换夜间阅读",
                "用\(.applicationName)切换夜间阅读",
                "\(.applicationName)切换夜间阅读"
            ],
            shortTitle: "切换夜间阅读",
            systemImageName: "moon.fill"
        )
        AppShortcut(
            intent: EnableNightReadingIntent(),
            phrases: [
                "在\(.applicationName)里开启夜间阅读",
                "用\(.applicationName)开启夜间阅读"
            ],
            shortTitle: "开启夜间阅读",
            systemImageName: "moon.fill"
        )
        AppShortcut(
            intent: DisableNightReadingIntent(),
            phrases: [
                "在\(.applicationName)里关闭夜间阅读",
                "用\(.applicationName)关闭夜间阅读"
            ],
            shortTitle: "关闭夜间阅读",
            systemImageName: "moon"
        )
    }
}