import AVFoundation
import VoiceKit

enum SpeechEngine: String, CaseIterable {
    case apple = "Apple"
    case preset = "Pocket TTS"
    case personal = "My Voice"
    #if canImport(MLXAudioTTS)
    case phonon = "Phonon"
    #endif

    var englishModel: EnglishModel {
        guard self == .preset else { return .full }
        return EnglishModel.playbackSelection(UserDefaults.standard.string(forKey: "voice.englishModel"))
    }
}

@MainActor
final class PocketAudio {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 24_000, channels: 1)!
    private var queued = 0
    private var enqueuedSamples = 0
    private var firstChunk: ContinuousClock.Instant?
    private var speed = 1.0
    private(set) var playing = false
    private(set) var gaps = 0
    var onStart: ((PocketRenderer.Result) -> Void)?

    func play(_ text: String, pack: VoicePack, voice: String?, english: EnglishModel, comparison: Bool = false, silentTest: Bool = false) async throws {
        let result = try await PocketRenderer.shared.render(text, pack: pack, voice: voice, english: english, allowReplay: !comparison)
        try await playSamples(result.samples, silentTest: silentTest) { onStart?(result) }
    }

    func playSamples(_ samples: [Float], silentTest: Bool, started: () -> Void) async throws {
        try enqueue(samples, silentTest: silentTest)
        try await drain(started)
    }

    private func configure(silentTest: Bool) throws {
        let defaults = UserDefaults.standard
        speed = defaults.object(forKey: "voice.speed") as? Double ?? 1
        let multiplier = defaults.object(forKey: "voice.pitch") as? Double ?? 1
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        if silentTest {
            try session.setCategory(.ambient)
        } else {
            try session.setCategory(.playback, mode: .spokenAudio)
        }
        try session.setActive(true)
        #endif
        engine.attach(player)
        if speed == 1 && multiplier == 1 {
            engine.connect(player, to: engine.mainMixerNode, format: format)
        } else {
            let pitch = AVAudioUnitTimePitch()
            pitch.rate = Float(speed)
            pitch.pitch = 1200 * log2(Float(multiplier))
            engine.attach(pitch)
            engine.connect(player, to: pitch, format: format)
            engine.connect(pitch, to: engine.mainMixerNode, format: format)
        }
        if silentTest { player.volume = 0 }
        try engine.start()
    }

    func enqueue(_ samples: [Float], silentTest: Bool) throws {
        try Task.checkCancellation()
        guard let length = AVAudioFrameCount(exactly: samples.count),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: length),
              let output = buffer.floatChannelData?[0] else { throw DictationError.format }
        buffer.frameLength = length
        output.update(from: samples, count: samples.count)

        if player.engine == nil { try configure(silentTest: silentTest) }
        guard engine.isRunning else { throw DictationError.format }
        if playing && queued == 0 { gaps += 1 }
        if firstChunk == nil { firstChunk = .now }
        queued += 1
        enqueuedSamples += samples.count
        player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in self?.queued -= 1 }
        }
    }

    // Only start early when synthesis is staying ahead at the selected speed.
    // On slower devices drain() starts playback once all samples are queued.
    func startIfReady(_ started: () -> Void) {
        guard !playing, let firstChunk else { return }
        let seconds = Double(enqueuedSamples) / (24_000 * speed)
        guard seconds >= 0.64, firstChunk.duration(to: .now) <= .seconds((seconds - 0.16 / speed) * 0.8) else { return }
        begin(started)
    }

    private func begin(_ started: () -> Void) {
        player.play()
        playing = true
        started()
    }

    func drain(_ started: () -> Void) async throws {
        try Task.checkCancellation()
        guard enqueuedSamples > 0, engine.isRunning else { throw DictationError.noInput }
        if !playing { begin(started) }
        while queued > 0 && engine.isRunning {
            try await Task.sleep(for: .milliseconds(25))
        }
    }

    func stop() {
        guard player.engine != nil else { return }
        player.stop()
        engine.stop()
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }
}
