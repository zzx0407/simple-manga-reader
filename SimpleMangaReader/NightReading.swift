import Foundation
import Combine
import SwiftUI
import UIKit

/// 夜间阅读的档位。前三档是预设，拖动任意滑块后自动切换到「自定义」。
enum NightReadingPreset: String, CaseIterable, Identifiable {
    case warmWhite
    case candle
    case amber
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .warmWhite: return "暖白"
        case .candle: return "烛光"
        case .amber: return "琥珀"
        case .custom: return "自定义"
        }
    }

    /// 预设对应的色温强度（0 = 不偏暖，1 = 最暖）；自定义档为 nil。
    var temperature: Double? {
        switch self {
        case .warmWhite: return 0.35
        case .candle: return 0.68
        case .amber: return 1.0
        case .custom: return nil
        }
    }

    /// 预设对应的额外调暗强度（0 = 不调暗，1 = 最暗）；自定义档为 nil。
    var dim: Double? {
        switch self {
        case .warmWhite: return 0.10
        case .candle: return 0.25
        case .amber: return 0.42
        case .custom: return nil
        }
    }
}

/// 夜间阅读的暖色乘法滤镜。
/// 用「每个像素乘以一个暖色系数」代替铺一层半透明黄色蒙版：
/// 黑色仍然是黑色，白色变暖，不会把漫画的暗部抬灰。
enum NightReadingColorMath {
    /// 色温拉满时的 RGB 倍数（琥珀色）。
    static let fullWarmRGB: (r: Double, g: Double, b: Double) = (1.0, 0.70, 0.40)
    /// 调暗拉满时，最多压到原亮度的这个倍数。
    static let minBrightnessFactor: Double = 0.5

    static func multiplier(temperature: Double, dim: Double) -> (r: Double, g: Double, b: Double) {
        let t = min(max(temperature, 0), 1)
        let d = min(max(dim, 0), 1)
        let r = 1.0 + (fullWarmRGB.r - 1.0) * t
        let g = 1.0 + (fullWarmRGB.g - 1.0) * t
        let b = 1.0 + (fullWarmRGB.b - 1.0) * t
        let brightness = 1.0 - (1.0 - minBrightnessFactor) * d
        return (r * brightness, g * brightness, b * brightness)
    }
}

/// 夜间阅读状态。漫画、小说、快捷指令、控制中心共用同一个单例。
@MainActor
final class NightReadingStore: ObservableObject {
    static let shared = NightReadingStore()

    static let enabledKey = "SimpleMangaReader.nightReading.enabled"
    static let presetKey = "SimpleMangaReader.nightReading.preset"
    static let temperatureKey = "SimpleMangaReader.nightReading.temperature"
    static let dimKey = "SimpleMangaReader.nightReading.dim"

    @Published var isEnabled: Bool {
        didSet { defaults.set(isEnabled, forKey: Self.enabledKey) }
    }
    @Published private(set) var preset: NightReadingPreset {
        didSet { defaults.set(preset.rawValue, forKey: Self.presetKey) }
    }
    /// 色温强度：0 保持原色，1 最暖（琥珀）。
    @Published private(set) var temperature: Double {
        didSet { defaults.set(temperature, forKey: Self.temperatureKey) }
    }
    /// 额外调暗强度：0 不调暗，1 压到原亮度的 50%。
    @Published private(set) var dim: Double {
        didSet { defaults.set(dim, forKey: Self.dimKey) }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isEnabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? false
        let storedPreset = NightReadingPreset(rawValue: defaults.string(forKey: Self.presetKey) ?? "") ?? .candle
        preset = storedPreset
        let fallbackTemp = storedPreset.temperature ?? 0.68
        let fallbackDim = storedPreset.dim ?? 0.25
        temperature = min(max(defaults.object(forKey: Self.temperatureKey) as? Double ?? fallbackTemp, 0), 1)
        dim = min(max(defaults.object(forKey: Self.dimKey) as? Double ?? fallbackDim, 0), 1)
    }

    var multiplier: (r: Double, g: Double, b: Double) {
        NightReadingColorMath.multiplier(temperature: temperature, dim: dim)
    }

    var multiplyColor: Color {
        let m = multiplier
        return Color(red: m.r, green: m.g, blue: m.b)
    }

    /// 白光经过滤镜之后的颜色，用于把小说主题色换算成暖色纸面。
    func filtered(_ color: UIColor) -> UIColor {
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        guard color.getRed(&r, green: &g, blue: &b, alpha: &a) else { return color }
        let m = multiplier
        return UIColor(
            red: min(max(r * CGFloat(m.r), 0), 1),
            green: min(max(g * CGFloat(m.g), 0), 1),
            blue: min(max(b * CGFloat(m.b), 0), 1),
            alpha: a
        )
    }

    // MARK: - 修改

    func setEnabled(_ value: Bool) {
        guard isEnabled != value else { return }
        isEnabled = value
    }

    @discardableResult
    func toggle() -> Bool {
        isEnabled.toggle()
        return isEnabled
    }

    /// 选择预设档位；`.custom` 不改变当前数值。
    func apply(preset newPreset: NightReadingPreset) {
        guard let t = newPreset.temperature, let d = newPreset.dim else { return }
        preset = newPreset
        temperature = t
        dim = d
    }

    func setTemperature(_ value: Double) {
        let clamped = min(max(value, 0), 1)
        if temperature != clamped {
            temperature = clamped
        }
        if preset != .custom {
            preset = .custom
        }
    }

    func setDim(_ value: Double) {
        let clamped = min(max(value, 0), 1)
        if dim != clamped {
            dim = clamped
        }
        if preset != .custom {
            preset = .custom
        }
    }
}

extension View {
    /// 夜间阅读暖色滤镜：关闭时乘以白色（恒等变换），不改变视图结构。
    @MainActor
    func nightReadingFilter(_ night: NightReadingStore) -> some View {
        colorMultiply(night.isEnabled ? night.multiplyColor : Color.white)
    }
}