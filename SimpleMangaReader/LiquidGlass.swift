import SwiftUI

enum LiquidGlassPreferences {
    static let enabledKey = "SimpleMangaReader.liquidGlassEnabled"
}

enum LiquidGlassVariant {
    case regular
    case clear
}

/// 统一的液态玻璃样式：iOS 26 及以上使用系统 Liquid Glass，
/// 不额外染色，自动跟随系统「透明 / 色调」设置；关闭开关或旧系统回退到普通半透明材质。
struct LiquidGlassModifier: ViewModifier {
    @AppStorage(LiquidGlassPreferences.enabledKey) private var glassEnabled = true

    var cornerRadius: CGFloat = 22
    var variant: LiquidGlassVariant = .regular
    var fallbackDark: Bool = false

    @ViewBuilder
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if glassEnabled {
            if #available(iOS 26.0, *) {
                switch variant {
                case .regular:
                    content.glassEffect(.regular, in: shape)
                case .clear:
                    content.glassEffect(.clear, in: shape)
                }
            } else {
                fallback(content, shape: shape)
            }
        } else {
            fallback(content, shape: shape)
        }
    }

    @ViewBuilder
    private func fallback(_ content: Content, shape: RoundedRectangle) -> some View {
        if fallbackDark {
            content
                .background(Color.black.opacity(0.55), in: shape)
                .overlay(shape.strokeBorder(Color.white.opacity(0.16), lineWidth: 0.8))
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(Color.white.opacity(0.28), lineWidth: 0.8))
        }
    }
}

extension View {
    func liquidGlass(
        cornerRadius: CGFloat = 22,
        variant: LiquidGlassVariant = .regular,
        fallbackDark: Bool = false
    ) -> some View {
        modifier(LiquidGlassModifier(
            cornerRadius: cornerRadius,
            variant: variant,
            fallbackDark: fallbackDark
        ))
    }
}
