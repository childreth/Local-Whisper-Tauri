#if canImport(MLXAudioTTS)
import Foundation
import MLXAudioTTS
import MLX
import VoiceKit

@MainActor final class Phonon {
    static let shared = Phonon()
    private var models: [SpeechLanguage: Task<PocketTTSModel, Error>] = [:]
    private var expiry: Task<Void, Never>?

    static func directory(_ language: SpeechLanguage) -> URL? {
        guard let url = Bundle.main.resourceURL?.appending(path: "MLXModels/phonon40-" + language.rawValue),
              FileManager.default.fileExists(atPath: url.appending(path: "model.safetensors").path) else { return nil }
        return url
    }

    func clear() {
        expiry?.cancel()
        expiry = nil
        for model in models.values { model.cancel() }
        models.removeAll()
    }

    private func releaseLater() {
        expiry?.cancel()
        expiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(60)) } catch { return }
            self?.clear()
        }
    }

    func prepare(_ language: SpeechLanguage) {
        guard let url = Self.directory(language) else { return }
        if models[language] == nil {
            models[language] = Task {
                try Task.checkCancellation()
                let model = try await PocketTTSModel.fromModelDirectory(url)
                guard model.sampleRate == 24_000 else { throw DictationError.format }
                return model
            }
        }
        releaseLater()
    }

    // A cancelled MLX stream may still be unwinding its decoder state.
    // Discard that model before starting a new utterance.
    private var active: (output: PocketAudio, language: SpeechLanguage)?

    func cancel(_ output: PocketAudio) {
        guard let current = active, current.output === output else { return }
        active = nil
        discard(current.language)
    }

    private func discard(_ language: SpeechLanguage) {
        models.removeValue(forKey: language)?.cancel()
    }

    func play(_ text: String, language: SpeechLanguage, output: PocketAudio, silent: Bool = false, voiceID: String? = nil,
              started: (Duration, Duration) -> Void) async throws {
        try Task.checkCancellation()
        guard active == nil else { throw CocoaError(.userCancelled) }
        active = (output, language)
        defer { if active?.output === output { active = nil } }
        let start = ContinuousClock.now
        prepare(language)
        guard let request = models[language] else { throw CocoaError(.fileNoSuchFile) }
        expiry?.cancel()
        defer { releaseLater() }
        let model: PocketTTSModel
        do { model = try await request.value }
        catch { cancel(output); throw error }
        try Task.checkCancellation()
        let load = start.duration(to: .now)
        // MLX uses SentencePiece directly, bypassing Phonon's Japanese processor.
        let input = Self.synthesisText(text, language: language)
        let choice = voiceID ?? UserDefaults.standard.string(forKey: PhononVoice.key(language)) ?? ""
        let voice = PhononVoice.find(choice, for: language)
        let stream = model.generateStream(text: input, voice: voice?.file.path, refAudio: nil, refText: nil, language: language.rawValue,
                                          generationParameters: model.defaultGenerationParameters, streamingInterval: 0.16)
        for try await event in stream {
            try Task.checkCancellation()
            guard case .audio(let audio) = event else { continue }
            let samples = audio.asArray(Float.self)
            guard !samples.isEmpty, samples.allSatisfy(\.isFinite) else { throw DictationError.noInput }
            try output.enqueue(samples, silentTest: silent)
            output.startIfReady { started(start.duration(to: .now), load) }
        }
        try await output.drain { started(start.duration(to: .now), load) }
    }

    static func timing(_ total: Duration, _ load: Duration) -> String {
        let ms: Duration.UnitsFormatStyle = .units(allowed: [.milliseconds], fractionalPart: .hide)
        return "Phonon · Started in " + total.formatted(ms) + " · Load " + load.formatted(ms)
    }

    nonisolated static func synthesisText(_ text: String, language: SpeechLanguage) -> String {
        guard language == .japanese else { return text }
        return text.filter { !$0.isWhitespace }.map(String.init).joined(separator: " ")
    }

    nonisolated static func sample(_ language: SpeechLanguage) -> String {
        switch language {
        case .english: EnglishSample.phrase
        case .spanish: "Hace una mañana preciosa. ¿Caminamos por el parque y nos reunimos con nuestros amigos para tomar un café?"
        case .portuguese: "Hoje está um dia lindo. Vamos passear no parque e tomar um café com os amigos?"
        case .japanese: "今日はいい天気ですね。公園を散歩して、友達とコーヒーを飲みませんか？"
        }
    }

    static func benchmark() async {
        let url = URL.cachesDirectory.appending(path: "PhononStream.txt")
        var report = Date.now.ISO8601Format() + "\n"
        for run in 0..<2 {
            for pack in SpeechLanguage.allCases {
                let output = PocketAudio()
                defer { output.stop() }
                do {
                    let phrase = Self.sample(pack)
                    let voices = PhononVoice.catalog.filter { $0.language == pack.rawValue }
                    let voice = run == 0 ? voices.first : voices.last
                    report += (voice?.name ?? "Default") + " · "
                    try await shared.play(phrase, language: pack, output: output, silent: true, voiceID: voice?.id) { total, load in
                        report += "\(pack.title) player start \(total) load \(load)"
                    }
                    report += " queue gaps \(output.gaps)\n"
                } catch { report += "\(pack.title) \(error.localizedDescription)\n" }
                try? report.write(to: url, atomically: true, encoding: .utf8)
            }
        }
    }
}
#endif
