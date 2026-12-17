import Foundation
import AVFoundation
import MediaPlayer
import UIKit
import SwiftUI
import Combine

/// 拦截实体音量键：上音量键 = 上一页，下音量键 = 下一页。
/// 1. 在当前 SwiftUI 视图层级里放一个 1×1 的真实宿主视图，里面挂几乎透明的 MPVolumeView，
///    让系统把音量 HUD 交给它而不是弹出系统音量条；
/// 2. 循环播放一段静音 WAV，保持音频会话活跃，让音量变化监听稳定触发；
/// 3. 每次按键后把系统音量复位到中间基准值，保证上下键都有可检测的变化空间。
final class VolumeKeyController: NSObject, ObservableObject {
    let objectWillChange = ObservableObjectPublisher()
    var onVolumeUp: (() -> Void)?
    var onVolumeDown: (() -> Void)?

    private let session = AVAudioSession.sharedInstance()
    private var observer: NSKeyValueObservation?
    private var volumeView: MPVolumeView?
    private weak var hostView: UIView?
    private var silencePlayer: AVAudioPlayer?

    private let baseline: Float = 0.5
    private var originalVolume: Float = 0.5
    private var isAdjusting = false
    private var isRunning = false

    /// 由 SwiftUI 的 HiddenVolumeViewHost 在宿主视图进入窗口时调用。
    func attach(to host: UIView) {
        hostView = host
        guard isRunning else { return }
        if volumeView?.superview !== host {
            volumeView?.removeFromSuperview()
            volumeView = nil
            installHiddenVolumeView()
        }
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true

        if volumeView == nil {
            installHiddenVolumeView()
        }

        do {
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            // 即使音频会话配置失败也继续尝试监听
        }

        startSilentAudio()
        originalVolume = session.outputVolume

        observer = session.observe(\.outputVolume, options: [.old, .new]) { [weak self] _, change in
            let newValue = change.newValue
            let oldValue = change.oldValue
            DispatchQueue.main.async { [weak self] in
                guard let self, self.isRunning, !self.isAdjusting else { return }
                self.ensureHiddenVolumeViewAttached()
                guard let newValue else { return }
                let old = oldValue ?? self.baseline
                let delta = newValue - old
                guard abs(delta) >= 0.003 else { return }

                if delta > 0 {
                    self.onVolumeUp?()
                } else {
                    self.onVolumeDown?()
                }
                self.resetToBaseline()
            }
        }

        // 等 MPVolumeView 的滑块子视图布局完成后再确认一次基准音量
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self, self.isRunning else { return }
            self.ensureHiddenVolumeViewAttached()
            self.setAdjusting()
            self.setSystemVolume(self.baseline)
        }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        observer = nil
        silencePlayer?.stop()
        silencePlayer = nil
        setSystemVolume(originalVolume)
        volumeView?.removeFromSuperview()
        volumeView = nil
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: - 静音保活音频

    private func startSilentAudio() {
        guard silencePlayer == nil else { return }
        do {
            let player = try AVAudioPlayer(data: Self.silentWAVData())
            player.numberOfLoops = -1
            player.volume = 0
            player.prepareToPlay()
            player.play()
            silencePlayer = player
        } catch {
            // 静音播放失败时仍保留音量监听
        }
    }

    private static func silentWAVData(durationSeconds: Double = 2.0, sampleRate: UInt32 = 8000) -> Data {
        let numChannels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let bytesPerSample = UInt32(bitsPerSample / 8)
        let numSamples = UInt32(Double(sampleRate) * durationSeconds)
        let dataSize = numSamples * bytesPerSample * UInt32(numChannels)
        let byteRate = sampleRate * UInt32(numChannels) * bytesPerSample
        let blockAlign = UInt16(UInt32(numChannels) * bytesPerSample)

        var d = Data()
        func put32(_ v: UInt32) { var x = v.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
        func put16(_ v: UInt16) { var x = v.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
        func putStr(_ s: String) { d.append(contentsOf: Array(s.utf8)) }

        putStr("RIFF"); put32(36 + dataSize); putStr("WAVE")
        putStr("fmt "); put32(16); put16(1); put16(numChannels)
        put32(sampleRate); put32(byteRate); put16(blockAlign); put16(bitsPerSample)
        putStr("data"); put32(dataSize)
        d.append(Data(count: Int(dataSize)))
        return d
    }

    // MARK: - 隐藏的 MPVolumeView

    private func installHiddenVolumeView(retriesLeft: Int = 8) {
        guard volumeView == nil else { return }
        if let host = hostView, host.window != nil {
            host.alpha = 0.01
            host.clipsToBounds = true
            host.isUserInteractionEnabled = false
            host.backgroundColor = .clear
            let view = MPVolumeView(frame: host.bounds)
            view.alpha = 1
            view.isUserInteractionEnabled = false
            view.showsVolumeSlider = true
            view.backgroundColor = .clear
            host.addSubview(view)
            volumeView = view
            setAdjusting()
            // 等 MPVolumeView 的私有滑块子视图完成布局后再设置音量
            DispatchQueue.main.async { [weak self] in
                self?.setSystemVolume(self?.baseline ?? 0.5)
            }
            return
        }
        guard retriesLeft > 0 else {
            installWindowFallbackVolumeView()
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            guard let self, self.isRunning else { return }
            self.installHiddenVolumeView(retriesLeft: retriesLeft - 1)
        }
    }

    /// 极端情况下宿主视图还没挂上时的兜底：屏幕外 1×1 的 MPVolumeView。
    private func installWindowFallbackVolumeView() {
        guard volumeView == nil, let window = Self.activeWindow() else { return }
        let view = MPVolumeView(frame: CGRect(x: -1000, y: -1000, width: 1, height: 1))
        view.alpha = 0.01
        view.isUserInteractionEnabled = false
        view.showsVolumeSlider = true
        view.backgroundColor = .clear
        window.addSubview(view)
        volumeView = view
        setAdjusting()
        DispatchQueue.main.async { [weak self] in
            self?.setSystemVolume(self?.baseline ?? 0.5)
        }
    }

    private func ensureHiddenVolumeViewAttached() {
        guard isRunning else { return }
        if let volumeView, volumeView.superview != nil, volumeView.window != nil {
            if let host = hostView, volumeView.superview !== host, host.window != nil {
                volumeView.removeFromSuperview()
                self.volumeView = nil
                installHiddenVolumeView()
            }
            return
        }
        volumeView?.removeFromSuperview()
        volumeView = nil
        installHiddenVolumeView()
    }

    private static func activeWindow() -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        if let key = scenes.flatMap({ $0.windows }).first(where: { $0.isKeyWindow }) {
            return key
        }
        return scenes.flatMap({ $0.windows }).first
    }

    // MARK: - 音量复位

    private func resetToBaseline() {
        isAdjusting = true
        setSystemVolume(baseline)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            self?.isAdjusting = false
        }
    }

    private func setAdjusting() {
        isAdjusting = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            self?.isAdjusting = false
        }
    }

    private func setSystemVolume(_ value: Float) {
        let clamped = max(0, min(1, value))
        guard let slider = volumeView?.subviews.compactMap({ $0 as? UISlider }).first else { return }
        // 只改 slider.value；sendActions 会触发系统的音量弹窗，不能调用
        slider.value = clamped
    }
}

/// 放在 SwiftUI 视图树里的 1×1 宿主视图，确保 MPVolumeView 真正处于当前页面的可见视图层级中。
struct HiddenVolumeViewHost: UIViewRepresentable {
    let controller: VolumeKeyController

    final class HostView: UIView {
        var onAttach: ((UIView) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil {
                onAttach?(self)
            }
        }
    }

    func makeUIView(context: Context) -> HostView {
        let host = HostView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        host.backgroundColor = .clear
        host.alpha = 0.01
        host.clipsToBounds = true
        host.isUserInteractionEnabled = false
        host.accessibilityElementsHidden = true
        host.onAttach = { [weak controller] view in
            controller?.attach(to: view)
        }
        return host
    }

    func updateUIView(_ uiView: HostView, context: Context) {}
}
