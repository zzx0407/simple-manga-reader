import Foundation
import AVFoundation
import MediaPlayer
import UIKit
import Combine

/// 拦截实体音量键：上音量键 = 上一页，下音量键 = 下一页。
/// 1. 在 key window 里放一个 1×1 几乎透明的 MPVolumeView，抑制系统音量 HUD；
/// 2. 循环播放一段静音 WAV，保持音频会话活跃，让音量变化监听稳定触发；
/// 3. 每次按键后把系统音量复位到中间基准值，保证上下键都有可检测的变化空间。
final class VolumeKeyController: NSObject, ObservableObject {
    let objectWillChange = ObservableObjectPublisher()
    var onVolumeUp: (() -> Void)?
    var onVolumeDown: (() -> Void)?

    private let session = AVAudioSession.sharedInstance()
    private var observer: NSKeyValueObservation?
    private var volumeView: MPVolumeView?
    private var silencePlayer: AVAudioPlayer?

    private let baseline: Float = 0.5
    private var originalVolume: Float = 0.5
    private var isAdjusting = false
    private var isRunning = false

    func start() {
        guard !isRunning else { return }
        isRunning = true

        installHiddenVolumeView()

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

    private func installHiddenVolumeView(retriesLeft: Int = 6) {
        guard volumeView == nil else { return }
        guard let window = Self.activeWindow() else {
            guard retriesLeft > 0 else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                guard let self, self.isRunning else { return }
                self.installHiddenVolumeView(retriesLeft: retriesLeft - 1)
            }
            return
        }
        // 放在窗口中间（1×1 点、极低透明度），确保在屏幕可见区域内，系统才会认这个音量视图并隐藏 HUD
        let view = MPVolumeView(frame: CGRect(
            x: window.bounds.midX,
            y: window.bounds.midY,
            width: 1,
            height: 1
        ))
        view.alpha = 0.02
        view.isUserInteractionEnabled = false
        view.clipsToBounds = true
        view.showsVolumeSlider = true
        view.backgroundColor = .clear
        window.addSubview(view)
        window.bringSubviewToFront(view)
        volumeView = view
        setAdjusting()
        setSystemVolume(baseline)
    }

    private func ensureHiddenVolumeViewAttached() {
        guard isRunning else { return }
        guard let window = Self.activeWindow() else { return }
        if volumeView == nil || volumeView?.superview == nil || volumeView?.window !== window {
            volumeView?.removeFromSuperview()
            volumeView = nil
            installHiddenVolumeView()
        }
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
