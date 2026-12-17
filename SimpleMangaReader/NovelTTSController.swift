import Foundation
import AVFoundation
import Combine

final class NovelTTSController: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published var isSpeaking = false
    @Published var isPaused = false
    @Published var sleepMinutes: Int?

    var onFinish: (() -> Void)?

    private let synthesizer = AVSpeechSynthesizer()
    private var sleepTimer: Timer?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    static func qualityRank(_ quality: AVSpeechSynthesisVoiceQuality) -> Int {
        switch quality {
        case .premium: return 3
        case .enhanced: return 2
        default: return 1
        }
    }

    static func qualityLabel(_ quality: AVSpeechSynthesisVoiceQuality) -> String {
        switch quality {
        case .premium: return "高级"
        case .enhanced: return "增强"
        default: return "基础"
        }
    }

    static func chineseVoices() -> [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.lowercased().hasPrefix("zh") }
            .sorted { lhs, rhs in
                let lq = qualityRank(lhs.quality)
                let rq = qualityRank(rhs.quality)
                if lq != rq { return lq > rq }
                let lcn = lhs.language == "zh-CN" || lhs.language.hasPrefix("zh-Hans")
                let rcn = rhs.language == "zh-CN" || rhs.language.hasPrefix("zh-Hans")
                if lcn != rcn { return lcn }
                return lhs.name < rhs.name
            }
    }

    static func voiceLabel(for voice: AVSpeechSynthesisVoice) -> String {
        let region: String
        if voice.language == "zh-CN" || voice.language.hasPrefix("zh-Hans") {
            region = "普通话"
        } else if voice.language == "zh-TW" || voice.language.hasPrefix("zh-Hant") {
            region = "台湾"
        } else if voice.language == "zh-HK" {
            region = "粤语"
        } else {
            region = voice.language
        }
        return "\(voice.name) · \(region) · \(qualityLabel(voice.quality))"
    }

    static func voice(for identifier: String) -> AVSpeechSynthesisVoice? {
        let voices = chineseVoices()
        if !identifier.isEmpty, let selected = voices.first(where: { $0.identifier == identifier }) {
            return selected
        }
        if let best = voices.first {
            return best
        }
        return AVSpeechSynthesisVoice(language: "zh-CN")
            ?? AVSpeechSynthesisVoice(language: "zh-Hans")
            ?? AVSpeechSynthesisVoice(language: "zh-TW")
    }

    func speak(text: String, rate: Double, voiceIdentifier: String = "") {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if synthesizer.isSpeaking || synthesizer.isPaused {
            synthesizer.stopSpeaking(at: .immediate)
        }
        configureSession()
        let utterance = AVSpeechUtterance(string: trimmed)
        utterance.voice = Self.voice(for: voiceIdentifier)
        utterance.rate = Float(min(max(rate, 0.1), 1.0))
        utterance.pitchMultiplier = 1.0
        utterance.preUtteranceDelay = 0.05
        synthesizer.speak(utterance)
        isSpeaking = true
        isPaused = false
    }

    func togglePlayPause(text: String, rate: Double, voiceIdentifier: String = "") {
        if synthesizer.isSpeaking || synthesizer.isPaused {
            if synthesizer.isPaused {
                synthesizer.continueSpeaking()
                isPaused = false
            } else {
                synthesizer.pauseSpeaking(at: .word)
                isPaused = true
            }
        } else {
            speak(text: text, rate: rate, voiceIdentifier: voiceIdentifier)
        }
    }

    func stop(resetTimer: Bool = true) {
        if synthesizer.isSpeaking || synthesizer.isPaused {
            synthesizer.stopSpeaking(at: .immediate)
        }
        isSpeaking = false
        isPaused = false
        if resetTimer {
            cancelTimer()
            sleepMinutes = nil
        }
    }

    func setSleepTimer(minutes: Int?) {
        cancelTimer()
        sleepMinutes = minutes
        guard let minutes else { return }
        sleepTimer = Timer.scheduledTimer(withTimeInterval: Double(minutes) * 60, repeats: false) { [weak self] _ in
            DispatchQueue.main.async {
                self?.stop()
            }
        }
    }

    func deactivateSession() {
        stop(resetTimer: true)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func cancelTimer() {
        sleepTimer?.invalidate()
        sleepTimer = nil
    }

    private func configureSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? session.setActive(true)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isSpeaking = false
            self.isPaused = false
            self.onFinish?()
        }
    }
}