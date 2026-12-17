import SwiftUI
import UIKit

struct VolumeToast: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let name: String
    let icon: String
}

/// 一个文件夹里的全部漫画文件，负责在当前卷读完/回退时无缝切换上一卷、下一卷。
struct VolumeReaderView: View {
    let volumes: [URL]

    @EnvironmentObject private var settings: ReaderSettings
    @EnvironmentObject private var history: ReadingHistoryStore

    @State private var currentIndex: Int
    @State private var startAtSaved: Bool
    @State private var controlsHidden = false
    @State private var toast: VolumeToast?

    init(volumes: [URL], startIndex: Int, resumeAtSaved: Bool = false) {
        self.volumes = volumes
        let upper = max(volumes.count - 1, 0)
        let clamped = min(max(startIndex, 0), upper)
        _currentIndex = State(initialValue: clamped)
        _startAtSaved = State(initialValue: resumeAtSaved)
    }

    private var currentURL: URL? {
        guard currentIndex >= 0, currentIndex < volumes.count else { return nil }
        return volumes[currentIndex]
    }

    private var hasPreviousVolume: Bool {
        currentIndex > 0
    }

    private var hasNextVolume: Bool {
        currentIndex + 1 < volumes.count
    }

    private var preloadURL: URL? {
        guard hasNextVolume, settings.seamlessNextVolume else { return nil }
        return volumes[currentIndex + 1]
    }

    var body: some View {
        ZStack {
            if let url = currentURL {
                volumeContent(for: url)
                    .id(url)
            }

            if let toast {
                VStack(spacing: 10) {
                    Image(systemName: toast.icon)
                        .font(.system(size: 34, weight: .semibold))
                        .foregroundStyle(Color.yellow)
                    Text(toast.title)
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(.white)
                    Text(toast.name)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 26)
                .padding(.vertical, 20)
                .frame(maxWidth: 300)
                .background(Color.black.opacity(0.9), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(Color.white.opacity(0.2), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.6), radius: 20, y: 8)
                .padding(.horizontal, 32)
                .transition(.scale(scale: 0.88).combined(with: .opacity))
                .allowsHitTesting(false)
                .zIndex(20)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: toast?.id)
        .navigationTitle(currentURL?.deletingPathExtension().lastPathComponent ?? "漫画")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(controlsHidden ? .hidden : .visible, for: .navigationBar)
        .statusBarHidden(controlsHidden)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                SettingsButton()
            }
        }
        .onAppear {
            applyKeepScreenOn()
        }
        .onChange(of: settings.keepScreenOn) { _, _ in
            applyKeepScreenOn()
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            MangaPreloadCache.shared.purgeAll()
        }
        .task(id: toast?.id) {
            guard let currentID = toast?.id else { return }
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if !Task.isCancelled, toast?.id == currentID {
                withAnimation(.easeInOut(duration: 0.2)) {
                    toast = nil
                }
            }
        }
    }

    private func applyKeepScreenOn() {
        UIApplication.shared.isIdleTimerDisabled = settings.keepScreenOn
    }

    @ViewBuilder
    private func volumeContent(for url: URL) -> some View {
        let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        let ext = url.pathExtension.lowercased()
        let prevAction: (() -> Void)? = (hasPreviousVolume && settings.seamlessPreviousVolume) ? { goToPreviousVolume() } : nil
        let nextAction: (() -> Void)? = (hasNextVolume && settings.seamlessNextVolume) ? { advanceToNextVolume() } : nil

        if isDir {
            ImageFolderReaderView(
                folderURL: url,
                startAtSaved: startAtSaved,
                controlsHidden: $controlsHidden,
                onReachStart: prevAction,
                onReachEnd: nextAction
            )
        } else if ext == "epub" {
            EpubReaderView(
                epubURL: url,
                startAtSaved: startAtSaved,
                controlsHidden: $controlsHidden,
                onReachStart: prevAction,
                onReachEnd: nextAction
            )
        } else if ext == "pdf" {
            PDFReaderView(
                pdfURL: url,
                startAtSaved: startAtSaved,
                controlsHidden: $controlsHidden,
                onReachStart: prevAction,
                onReachEnd: nextAction
            )
        } else {
            ZipReaderView(
                zipURL: url,
                startAtSaved: startAtSaved,
                preloadURL: preloadURL,
                controlsHidden: $controlsHidden,
                onReachStart: prevAction,
                onReachEnd: nextAction
            )
        }
    }

    private func advanceToNextVolume() {
        guard currentIndex + 1 < volumes.count else { return }
        currentIndex += 1
        startAtSaved = false
        controlsHidden = false
        if let url = currentURL {
            showToast(VolumeToast(
                title: "已自动进入下一卷",
                name: url.lastPathComponent,
                icon: "arrow.right.circle.fill"
            ))
        }
    }

    private func goToPreviousVolume() {
        guard currentIndex > 0 else { return }
        currentIndex -= 1
        startAtSaved = true
        controlsHidden = false
        if let url = currentURL {
            showToast(VolumeToast(
                title: "已返回上一卷",
                name: url.lastPathComponent,
                icon: "arrow.left.circle.fill"
            ))
        }
    }

    private func showToast(_ newToast: VolumeToast) {
        toast = newToast
        if settings.hapticsEnabled {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }
}