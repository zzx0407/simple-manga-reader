import SwiftUI
import UIKit

enum PageSource: Sendable {
    case images([URL])
    case pdf(PDFDocumentHandle)

    var pageCount: Int {
        switch self {
        case .images(let urls):
            return urls.count
        case .pdf(let handle):
            return handle.pageCount
        }
    }
}

struct PagedReader: View {
    let source: PageSource

    @EnvironmentObject private var settings: ReaderSettings
    @State private var index = 0
    @State private var image: UIImage?

    private struct LoadKey: Equatable {
        let index: Int
        let autoCrop: Bool
        let smoothing: Bool
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .ignoresSafeArea()
            } else {
                ProgressView()
                    .tint(.white)
            }
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 30)
                .onEnded { value in
                    if value.translation.width < -50 {
                        next()
                    } else if value.translation.width > 50 {
                        previous()
                    }
                }
        )
        .overlay(alignment: .bottom) {
            HStack(spacing: 24) {
                Button {
                    previous()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.title3.weight(.semibold))
                }
                .disabled(index == 0)

                Text("\(index + 1) / \(source.pageCount)")
                    .font(.subheadline.monospacedDigit())

                Button {
                    next()
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.title3.weight(.semibold))
                }
                .disabled(index >= source.pageCount - 1)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(.black.opacity(0.55), in: Capsule())
            .padding(.bottom, 12)
        }
        .task(id: LoadKey(
            index: index,
            autoCrop: settings.autoCropEnabled,
            smoothing: settings.smoothingEnabled
        )) {
            await loadCurrent()
        }
    }

    private func next() {
        if index < source.pageCount - 1 {
            index += 1
        }
    }

    private func previous() {
        if index > 0 {
            index -= 1
        }
    }

    @MainActor
    private func loadCurrent() async {
        image = nil
        guard index >= 0, index < source.pageCount else { return }

        let currentIndex = index
        let source = self.source
        let autoCrop = settings.autoCropEnabled
        let smoothing = settings.smoothingEnabled
        // 屏幕的物理像素尺寸，用来把页面缩到刚好铺满屏幕，避免 GPU 再做一次缩放
        let bounds = UIScreen.main.bounds
        let screenScale = UIScreen.main.scale
        let viewport = CGSize(width: bounds.width * screenScale, height: bounds.height * screenScale)

        let loaded = await Task.detached(priority: .userInitiated) { () -> UIImage? in
            PageRenderer.render(
                source: source,
                index: currentIndex,
                autoCrop: autoCrop,
                smoothing: smoothing,
                viewport: viewport
            )
        }.value
        guard !Task.isCancelled else { return }
        image = loaded
    }
}