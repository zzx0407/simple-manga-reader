import WidgetKit
import SwiftUI
import AppIntents

@available(iOS 18.0, *)
struct NightReadingControl: ControlWidget {
    static let kind: String = "com.zzx.simplemangareader.nightreading"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: NightReadingControlIntent()) {
                Label("夜间阅读", systemImage: "moon.fill")
            }
        }
        .displayName("夜间阅读")
        .description("切换简易阅读的夜间阅读画面")
    }
}

@main
struct SimpleMangaReaderControlBundle: WidgetBundle {
    var body: some Widget {
        if #available(iOS 18.0, *) {
            NightReadingControl()
        }
    }
}