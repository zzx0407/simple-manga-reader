import AppIntents
import Foundation

/// 控制中心「夜间阅读」按钮的意图：点一下打开 App 并切换夜间阅读。
/// 不依赖 App Group，自签安装也能用；同时编入 App 与小组件扩展两个 target。
/// 不在「快捷指令」App 里重复出现（只给控制中心用）。
struct NightReadingControlIntent: AppIntent {
    static let title: LocalizedStringResource = "切换夜间阅读"
    static var openAppWhenRun: Bool { true }
    static var isDiscoverable: Bool { false }

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            _ = NightReadingStore.shared.toggle()
        }
        return .result()
    }
}