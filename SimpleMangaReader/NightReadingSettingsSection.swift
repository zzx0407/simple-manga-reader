import SwiftUI

/// 漫画设置和小说设置共用的「夜间阅读」区块。
struct NightReadingSettingsSection: View {
    @ObservedObject private var night = NightReadingStore.shared

    private var enabledBinding: Binding<Bool> {
        Binding(
            get: { night.isEnabled },
            set: { night.setEnabled($0) }
        )
    }

    private var presetBinding: Binding<NightReadingPreset> {
        Binding(
            get: { night.preset },
            set: { night.apply(preset: $0) }
        )
    }

    private var temperatureBinding: Binding<Double> {
        Binding(
            get: { night.temperature },
            set: { night.setTemperature($0) }
        )
    }

    private var dimBinding: Binding<Double> {
        Binding(
            get: { night.dim },
            set: { night.setDim($0) }
        )
    }

    private var temperatureText: String {
        if night.temperature <= 0.005 { return "原色" }
        return "偏暖 \(Int((night.temperature * 100).rounded()))%"
    }

    private var dimText: String {
        if night.dim <= 0.005 { return "不调暗" }
        return "额外调暗 \(Int((night.dim * 50).rounded()))%"
    }

    var body: some View {
        Section {
            Toggle("夜间阅读", isOn: enabledBinding)

            Picker("档位", selection: presetBinding) {
                ForEach(NightReadingPreset.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .disabled(!night.isEnabled)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("色温")
                    Spacer()
                    Text(temperatureText)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(value: temperatureBinding, in: 0...1)
                    .tint(.orange)
            }
            .disabled(!night.isEnabled)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("亮度")
                    Spacer()
                    Text(dimText)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(value: dimBinding, in: 0...1)
                    .tint(.orange)
            }
            .disabled(!night.isEnabled)

            if night.isEnabled {
                previewRow
            }
        } header: {
            Text("夜间阅读")
        } footer: {
            Text("按色温给画面乘一层暖色并额外压低亮度：黑色仍是黑色，白色变暖，不会像铺黄色蒙版那样发灰。默认三档为暖白、烛光、琥珀，拖动滑块后自动变为「自定义」。漫画和小说共用同一个开关与参数。")
        }

        Section {
            Text("系统的夜览、降低白点值作用在整块屏幕上，App 无法直接开关。想要整屏护眼，请到「设置 › 显示与亮度 › 夜览」或「设置 › 辅助功能 › 显示与文字大小 › 降低白点值」手动开启；也可以在快捷指令 App 里添加系统动作「设置夜览」「设置降低白点值」。")
                .font(.footnote)
                .foregroundStyle(.secondary)
        } header: {
            Text("系统整屏护眼")
        }
    }

    private var previewRow: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white)
                VStack(alignment: .leading, spacing: 4) {
                    RoundedRectangle(cornerRadius: 1.5).fill(Color.black.opacity(0.82)).frame(width: 34, height: 4)
                    RoundedRectangle(cornerRadius: 1.5).fill(Color.black.opacity(0.82)).frame(width: 28, height: 4)
                    RoundedRectangle(cornerRadius: 1.5).fill(Color.black.opacity(0.82)).frame(width: 32, height: 4)
                }
            }
            .frame(width: 58, height: 44)
            .padding(4)
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color.black, lineWidth: 2.5)
            )
            .colorMultiply(night.multiplyColor)

            VStack(alignment: .leading, spacing: 2) {
                Text("预览")
                    .font(.subheadline)
                Text("白色变成暖纸色，黑色边框保持不变")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
    }
}