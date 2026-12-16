import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settings: ReaderSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("自动裁剪空白页边", isOn: $settings.autoCropEnabled)
                } footer: {
                    Text("自动识别并裁掉页面四周的纯色空白边，白边、黑边和彩色页都会处理。")
                }

                Section {
                    Toggle("缩放时高质量抗锯齿", isOn: $settings.smoothingEnabled)
                } footer: {
                    Text("把扫描页缩小到屏幕尺寸时使用 Lanczos 重采样，减轻网点产生的摩尔纹。")
                }
            }
            .navigationTitle("阅读设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

struct SettingsButton: View {
    @EnvironmentObject private var settings: ReaderSettings
    @State private var showSettings = false

    var body: some View {
        Button {
            showSettings = true
        } label: {
            Label("阅读设置", systemImage: "gearshape")
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environmentObject(settings)
        }
    }
}