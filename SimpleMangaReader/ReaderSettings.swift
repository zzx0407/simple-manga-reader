import Foundation
import Combine

@MainActor
final class ReaderSettings: ObservableObject {
    /// 自动裁掉页面四周的纯色空白边。
    @Published var autoCropEnabled: Bool {
        didSet { defaults.set(autoCropEnabled, forKey: Keys.autoCrop) }
    }

    /// 缩放页面时使用高质量 Lanczos 重采样，减轻网点摩尔纹。
    @Published var smoothingEnabled: Bool {
        didSet { defaults.set(smoothingEnabled, forKey: Keys.smoothing) }
    }

    private let defaults: UserDefaults

    private enum Keys {
        static let autoCrop = "SimpleMangaReader.autoCropEnabled"
        static let smoothing = "SimpleMangaReader.smoothingEnabled"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        autoCropEnabled = defaults.object(forKey: Keys.autoCrop) as? Bool ?? true
        smoothingEnabled = defaults.object(forKey: Keys.smoothing) as? Bool ?? true
    }
}