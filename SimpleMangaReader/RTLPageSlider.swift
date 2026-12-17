import SwiftUI

/// 从右到左的进度条：最小值（第 1 页）在最右侧，最大值（最后一页）在最左侧。
struct RTLPageSlider: View {
    let value: Double
    let maxValue: Double
    let onEditingChanged: (Bool) -> Void
    let onChange: (Double) -> Void

    @State private var isDragging = false

    var body: some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            let inset: CGFloat = 12
            let usable = max(width - inset * 2, 1)
            let fraction = maxValue > 0 ? min(max(CGFloat(value / maxValue), 0), 1) : 0
            let trackRight = width - inset
            let fillWidth = fraction * usable
            let thumbX = trackRight - fillWidth
            let midY = geometry.size.height / 2

            ZStack(alignment: .topLeading) {
                Capsule()
                    .fill(Color.white.opacity(0.25))
                    .frame(width: usable, height: 4)
                    .position(x: width / 2, y: midY)

                if fillWidth > 0.5 {
                    Capsule()
                        .fill(Color.white)
                        .frame(width: fillWidth, height: 4)
                        .position(x: trackRight - fillWidth / 2, y: midY)
                }

                Circle()
                    .fill(Color.white)
                    .frame(width: 24, height: 24)
                    .shadow(color: Color.black.opacity(0.35), radius: 3, x: 0, y: 1)
                    .position(x: thumbX, y: midY)
            }
            .frame(width: width, height: geometry.size.height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        if !isDragging {
                            isDragging = true
                            onEditingChanged(true)
                        }
                        let clampedX = min(max(gesture.location.x - inset, 0), usable)
                        let newFraction = 1 - clampedX / usable
                        onChange(Double(newFraction) * maxValue)
                    }
                    .onEnded { _ in
                        isDragging = false
                        onEditingChanged(false)
                    }
            )
        }
        .frame(height: 34)
    }
}