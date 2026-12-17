import Foundation
import AVFoundation
import MediaPlayer
import SwiftUI
import UIKit
import Combine

/// 拦截实体音量键：上音量键 = 上一页，下音量键 = 下一页。
/// 使用隐藏 MPVolumeView 在触发后把系统音量恢复原值。
final class VolumeKeyController: NSObject, ObservableObject {
    let objectWillChange = ObservableObjectPublisher()
    var onVolumeUp: (() -> Void)?
    var onVolumeDown: (() -> Void)?
    var onVolumeChanged: (() -> Void)?

    private let volumeView = MPVolumeView(frame: CGRect(x: 0, y: 0, width: 44, height: 44))
    private var lastVolume: Float = 0
    private var isObserving = false
    private var isResetting = false
    private var sessionActive = false

    func start() {
        guard !isObserving else { return }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            sessionActive = true
        } catch {
            // 即使音频会话配置失败也继续尝试监听
        }
        lastVolume = session.outputVolume
        session.addObserver(self, forKeyPath: #keyPath(AVAudioSession.outputVolume), options: [.new], context: nil)
        isObserving = true
    }

    func stop() {
        guard isObserving else { return }
        let session = AVAudioSession.sharedInstance()
        session.removeObserver(self, forKeyPath: #keyPath(AVAudioSession.outputVolume))
        isObserving = false
        if sessionActive {
            try? session.setActive(false, options: [.notifyOthersOnDeactivation])
            sessionActive = false
        }
    }

    func attach(to container: UIView) {
        if volumeView.superview !== container {
            volumeView.removeFromSuperview()
            volumeView.frame = container.bounds
            volumeView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            container.addSubview(volumeView)
            volumeView.setNeedsLayout()
            volumeView.layoutIfNeeded()
        }
    }

    override func observeValue(
        forKeyPath keyPath: String?,
        of object: Any?,
        change: [NSKeyValueChangeKey: Any]?,
        context: UnsafeMutableRawPointer?
    ) {
        guard keyPath == #keyPath(AVAudioSession.outputVolume) else { return }
        guard let newValue = change?[.newKey] as? Float else { return }
        if isResetting { return }
        let previous = lastVolume
        let delta = newValue - previous
        guard abs(delta) > 0.001 else { return }

        DispatchQueue.main.async { [weak self] in
            guard let self, self.isObserving else { return }
            if delta > 0 {
                self.onVolumeUp?()
            } else {
                self.onVolumeDown?()
            }
            self.resetVolume(to: previous)
        }
    }

    private func resetVolume(to target: Float) {
        guard let slider = findSlider(in: volumeView) else { return }
        isResetting = true
        slider.setValue(target, animated: false)
        slider.sendActions(for: .touchUpInside)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.isResetting = false
        }
    }

    private func findSlider(in view: UIView) -> UISlider? {
        if let slider = view as? UISlider { return slider }
        for sub in view.subviews {
            if let slider = findSlider(in: sub) { return slider }
        }
        return nil
    }
}

struct VolumeKeyInterceptorView: UIViewRepresentable {
    let controller: VolumeKeyController

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: CGRect(x: 0, y: 0, width: 44, height: 44))
        view.backgroundColor = .clear
        controller.attach(to: view)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        controller.attach(to: uiView)
    }
}