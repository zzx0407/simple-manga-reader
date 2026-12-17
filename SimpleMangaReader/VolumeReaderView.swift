import SwiftUI
import UIKit

/// 一个文件夹里的全部漫画文件，负责在当前卷读完后无缝切换到下一卷。
struct VolumeReaderView: View {
    let volumes: [URL]

    @State private var currentIndex: Int
    @State private var startFromBeginning = false
    @State private var toastText: String?
    @State private var toastSerial = 0

    init(volumes: [URL], startIndex: Int) {
        self.volumes = volumes
        let upper = max(volumes.count - 1, 0)
        _currentIndex = State(initialValue: min(max(startIndex, 0), upper))
    }

    private var currentURL: URL? {
        guard currentIndex >= 0, currentIndex < volumes.count else { return nil }
        return volumes[currentIndex]
    }

    private var hasNextVolume: Bool {
        currentIndex + 1 < volumes.count
    }

    var body: some View {
        ZStack {
            if let url = currentURL {
                volumeContent(for: url)
                    .id(url)
            }

            if let toastText {
                VStack {
                    Spacer()
                    Text(toastText)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.black.opacity(0.78), in: Capsule())
                        .padding(.horizontal, 24)
                        .padding(.bottom, 118)
                }
                .transition(.opacity)
                .allowsHitTesting(false)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: toastText)
        .navigationTitle(currentURL?.deletingPathExtension().lastPathComponent ?? "漫画")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                SettingsButton()
            }
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .task(id: toastSerial) {
            guard toastText != nil else { return }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if !Task.isCancelled {
                toastText = nil
            }
        }
    }

    @ViewBuilder
    private func volumeContent(for url: URL) -> some View {
        if url.pathExtension.lowercased() == "pdf" {
            PDFReaderView(
                pdfURL: url,
                startFromBeginning: startFromBeginning,
                onReachEnd: hasNextVolume ? { advanceToNextVolume() } : nil
            )
        } else {
            ZipReaderView(
                zipURL: url,
                startFromBeginning: startFromBeginning,
                onReachEnd: hasNextVolume ? { advanceToNextVolume() } : nil
            )
        }
    }

    private func advanceToNextVolume() {
        guard currentIndex + 1 < volumes.count else { return }
        currentIndex += 1
        startFromBeginning = true
        if let url = currentURL {
            toastText = "已自动进入下一卷：\(url.lastPathComponent)"
        }
        toastSerial += 1
    }
}