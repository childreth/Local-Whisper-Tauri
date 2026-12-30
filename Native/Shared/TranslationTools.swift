import VoiceKit
import SwiftUI
import Translation
import AVFoundation

@available(iOS 18, macOS 15, *)
private struct LanguagePair {
    let language: SpeechLanguage
    static let source = Locale.Language(identifier: "en")
    var target: Locale.Language { .init(identifier: language.rawValue) }
    var pair: TranslationSession.Configuration {
        .init(source: Self.source, target: target)
    }
}

@available(iOS 18, macOS 15, *)
struct LanguageSetup: View {
    let language: SpeechLanguage
    @Environment(\.scenePhase) private var scene
    @State private var status: LanguageAvailability.Status?
    @State private var request: TranslationSession.Configuration?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch status {
            case .installed:
                Label("English → \(language.title) ready offline", systemImage: "checkmark.circle")
            case .supported:
                Button("Download English and \(language.title)") {
                    error = nil
                    request = LanguagePair(language: language).pair
                }.disabled(request != nil)
            case .unsupported:
                Text("English → \(language.title) is unavailable on this device.")
            default:
                Text("Checking English and \(language.title)…")
            }
            if request != nil { ProgressView("Preparing translation…") }
            if let error { Text(error).foregroundStyle(.red).font(.caption) }
        }
        .task(id: scene) {
            if scene == .active {
                status = await LanguageAvailability().status(from: LanguagePair.source, to: LanguagePair(language: language).target)
            }
        }
        .translationTask(request) { session in
            do {
                try await session.prepareTranslation()
                status = .installed
                error = nil
            } catch { self.error = error.localizedDescription }
            request = nil
        }
    }
}

// The source is already in History before Apple can prompt for language data.
// Retrying works from the saved text without retaining microphone audio.
@available(iOS 18, macOS 15, *)
struct NoteTranslation: View {
    let requestedTarget: SpeechLanguage
    private var language: SpeechLanguage { requestedTarget }
    private var configuration: TranslationSession.Configuration {
        .init(source: .init(identifier: note.source.rawValue), target: .init(identifier: requestedTarget.rawValue))
    }
    let note: Note
    let automaticallyStart: Bool
    @State private var request: TranslationSession.Configuration?
    @State private var failure: String?

    var body: some View {
        VStack(spacing: 6) {
            if request != nil {
                ProgressView("Translating to \(language.title)…")
            } else {
                if let failure {
                    Text(note.source.title + " saved. " + failure).font(.callout).foregroundStyle(.secondary)
                }
                Button("Translate to \(language.title)") { request = configuration }
            }
        }
        .onAppear {
            if automaticallyStart && request == nil && failure == nil { request = configuration }
        }
        .translationTask(request) { session in
            do {
                let response = try await session.translate(note.text)
                try Task.checkCancellation()
                guard note.target == requestedTarget else { return }
                try note.saveTranslation(response.targetText)
            } catch { failure = error.localizedDescription }
            request = nil
        }
    }
}

@MainActor @Observable
final class ReadAloud: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private var utterance: AVSpeechUtterance?
    private var playbackTask: Task<Void, Never>?
    private var audio: PocketAudio?
    var notice: String?
    var speaking: Bool { utterance != nil || playbackTask != nil }

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    var comparingModel: EnglishModel?
    var measurements: [EnglishModel: String] = [:]

    func toggle(_ text: String, language: String, compare: EnglishModel? = nil, phononVoice: String? = nil) {
        if speaking { stop(); return }
        notice = nil
        let defaults = UserDefaults.standard
        var engine = SpeechEngine(rawValue: defaults.string(forKey: "voice.engine") ?? "") ?? .apple
        #if canImport(MLXAudioTTS)
        if phononVoice != nil { engine = .phonon }
        #endif
        guard engine != .apple else { apple(text, language); return }
        #if canImport(MLXAudioTTS)
        if engine == .phonon {
            guard let pack = SpeechLanguage(rawValue: String(language.prefix(2))), Phonon.directory(pack) != nil else {
                notice = "Using Apple for this language."
                apple(text, language)
                return
            }
            let output = PocketAudio()
            audio = output
            notice = "Preparing Phonon…"
            playbackTask = Task {
                do {
                    try await Phonon.shared.play(text, language: pack, output: output, voiceID: phononVoice) { total, load in
                        notice = Phonon.timing(total, load)
                    }
                    try Task.checkCancellation()
                } catch {
                    guard !Task.isCancelled else { return }
                    stop()
                    if output.playing {
                        notice = "Phonon playback was interrupted."
                    } else {
                        notice = "Phonon unavailable. Using Apple."
                        apple(text, language)
                    }
                    return
                }
                stop()
            }
            return
        }
        #endif
        let english = compare ?? engine.englishModel
        guard let pack = VoicePack(locale: language), pack == .english ? english.installed : pack.installed,
              engine != .personal || Pocket.clonedPacks.contains(pack) else {
            notice = "Using Apple for this language."
            apple(text, language)
            return
        }
        let selected = defaults.string(forKey: "voice.preset." + pack.rawValue) ?? pack.defaultVoice
        let voice = engine == .personal ? nil : selected
        comparingModel = compare
        let output = PocketAudio()
        audio = output
        notice = "Preparing full phrase…"
        if let compare { measurements[compare] = "Generating…" }
        let start = ContinuousClock.now
        output.onStart = { [weak self] result in
            func timing(_ duration: Duration) -> String {
                duration.formatted(.units(allowed: [.milliseconds], fractionalPart: .hide))
            }
            let total = timing(start.duration(to: .now))
            let details = "Load " + timing(result.load) + " · Generate " + timing(result.synthesis)
            if let compare {
                self?.measurements[compare] = total + " to start · " + details
                self?.notice = nil
            } else {
                let label = pack == .english ? english.rawValue + " · " : ""
                self?.notice = result.replay ? "Replay · " + total : label + "Started in " + total + " · " + details
            }
        }
        playbackTask = Task {
            do {
                try await output.play(text, pack: pack, voice: voice, english: english, comparison: compare != nil)
                try Task.checkCancellation()
            } catch {
                guard !Task.isCancelled else { return }
                if let compare {
                    measurements[compare] = "Preview failed. Try again."
                    notice = nil
                    stop()
                    return
                }
                notice = "Pocket TTS unavailable. Using Apple."
                output.stop()
                audio = nil
                playbackTask = nil
                apple(text, language)
                return
            }
            stop()
        }
    }

    private func apple(_ text: String, _ language: String) {
        let phrase = AVSpeechUtterance(string: text)
        phrase.voice = Playback.voice(for: language)
        let defaults = UserDefaults.standard
        let speed = defaults.object(forKey: "voice.speed") as? Double ?? 1
        phrase.rate = AVSpeechUtteranceDefaultSpeechRate * Float(speed)
        phrase.pitchMultiplier = Float(defaults.object(forKey: "voice.pitch") as? Double ?? 1)
        utterance = phrase
        synthesizer.speak(phrase)
    }

    func stop() {
        if let comparingModel, measurements[comparingModel] == "Generating…" {
            measurements[comparingModel] = nil
        }
        comparingModel = nil
        playbackTask?.cancel()
        playbackTask = nil
        #if canImport(MLXAudioTTS)
        if let audio { Phonon.shared.cancel(audio) }
        #endif
        audio?.stop()
        audio = nil
        utterance = nil
        synthesizer.stopSpeaking(at: .immediate)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in
            if let current = self.utterance, ObjectIdentifier(current) == id { self.utterance = nil }
        }
    }
}

private enum Playback {
    static func choices(_ language: String) -> [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.prefix(2) == language.prefix(2) }
            .sorted {
                if $0.quality != $1.quality { return $0.quality.rawValue > $1.quality.rawValue }
                if $0.language != $1.language { return $0.language == language || ($1.language != language && $0.language < $1.language) }
                return $0.name < $1.name
            }
    }

    static func voice(for language: String) -> AVSpeechSynthesisVoice? {
        let defaults = UserDefaults.standard
        let id = defaults.string(forKey: "voice." + language) ?? ""
        if !id.isEmpty, let selected = AVSpeechSynthesisVoice(identifier: id) { return selected }
        if defaults.bool(forKey: "voice.best"), let best = choices(language).first,
           best.quality != .default { return best }
        return AVSpeechSynthesisVoice(language: language)
    }
}

struct VoiceSettings: View {
    @Environment(\.scenePhase) private var scene
    @AppStorage("voice.engine") private var engine = SpeechEngine.apple
    @AppStorage("voice.en-US") private var english = ""
    @AppStorage("voice.pt-BR") private var portuguese = ""
    @AppStorage("voice.ja-JP") private var japanese = ""
    @AppStorage("voice.es-MX") private var spanish = ""
    @AppStorage("voice.best") private var best = false
    @AppStorage("voice.autoplay") private var autoplay = false
    @AppStorage("voice.speed") private var speed = 1.0
    @AppStorage("voice.pitch") private var pitch = 1.0
    @State private var setup = PocketSetup()
    @State private var preview = ReadAloud()
    @State private var previewLanguage = ""
    @State private var voices: [String: [AVSpeechSynthesisVoice]] = [:]

    var body: some View {
        Form {
            Section {
                Picker("Speech engine", selection: $engine) {
                    ForEach(SpeechEngine.allCases, id: \.self) { Text($0 == .preset ? "Pocket" : $0.rawValue).tag($0) }
                }.pickerStyle(.segmented).disabled(setup.busy)
            } header: { Text("Speech engine") } footer: {
                if engine != .apple {
                    Text("Apple handles unsupported languages, missing voices and playback errors.")
                }
            }
            if engine == .apple {
                appleSettings
            } else if engine == .preset || engine == .personal {
                PocketSettings(engine: $engine, preview: preview, setup: setup)
            }
            #if canImport(MLXAudioTTS)
            if engine == .phonon {
                Section {
                    ForEach(SpeechLanguage.allCases, id: \.self) { pack in
                        PhononVoiceLink(language: pack)
                    }
                } header: { Text("Phonon 40M") } footer: {
                    Text("Speech streams on device. Recently used voices stay ready for one minute.")
                }
            }
            Section {
                NavigationLink("MLX experiments") { MLXExperiment() }
                    .disabled(setup.busy || preview.speaking)
            }
            #endif
            Section("Preview selected engine") {
                if engine != .preset { previewButton("English", "en-US", "Hello! How are you today?") }
                previewButton("Spanish", "es-MX", "¡Hola! ¿Cómo estás hoy?")
                previewButton("Portuguese", "pt-BR", "Olá! Como você está hoje?")
                previewButton("Japanese", "ja-JP", "こんにちは。今日はいい天気ですね。")
                if preview.comparingModel == nil, let notice = preview.notice { Text(notice).font(.caption).foregroundStyle(.secondary) }
            }.disabled(setup.busy)
            Section("Playback") {
                Toggle("Auto-play new translations", isOn: $autoplay)
                adjustment("Speed", $speed, 0.5...1.5)
                adjustment("Pitch", $pitch, 0.75...1.25)
                Button("Reset speed and pitch") { speed = 1; pitch = 1 }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Voice & Playback")
        .onChange(of: engine) {
            preview.stop()
            preview.notice = nil
            previewLanguage = ""
            setup.error = nil
            if engine != .preset && engine != .personal { PocketRenderer.shared.clear() }
            #if canImport(MLXAudioTTS)
            if engine != .phonon { Phonon.shared.clear() }
            #endif
        }
        .onChange(of: scene, initial: true) {
            if scene == .active {
                voices = ["en-US": Playback.choices("en-US"), "es-MX": Playback.choices("es-MX"), "ja-JP": Playback.choices("ja-JP"), "pt-BR": Playback.choices("pt-BR")]
            } else { preview.stop() }
            if scene == .background { setup.job?.cancel() }
        }
        .onDisappear { setup.job?.cancel(); preview.stop() }
    }

    private var appleSettings: some View {
        Section {
            voicePicker("English", "en-US", $english)
            voicePicker("Spanish", "es-MX", $spanish)
            voicePicker("Portuguese", "pt-BR", $portuguese)
            voicePicker("Japanese", "ja-JP", $japanese)
            Toggle("Prefer highest quality", isOn: $best)
        } header: { Text("Apple voices") } footer: {
            Text("Quality preference applies only to Automatic.")
            #if os(iOS)
            Text("Get more voices in iPhone Settings → Accessibility → Read & Speak → Voices.")
            #endif
        }
    }

    private func adjustment(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        VStack {
            LabeledContent(title, value: value.wrappedValue.formatted(.percent.precision(.fractionLength(0))))
            Slider(value: value, in: range, step: 0.05).accessibilityLabel(title)
        }
    }

    private func voicePicker(_ title: String, _ language: String, _ selection: Binding<String>) -> some View {
        let options = voices[language] ?? []
        return Picker(title, selection: selection) {
            Text("Automatic").tag("")
            if !selection.wrappedValue.isEmpty && !options.contains(where: { $0.identifier == selection.wrappedValue }) {
                Text("Unavailable · Using automatic").tag(selection.wrappedValue)
            }
            ForEach(options, id: \.identifier) { voice in
                let quality = voice.quality == .premium ? "Premium" : voice.quality == .enhanced ? "Enhanced" : "Default"
                Text("\(voice.name) · \(voice.language) · \(quality)").tag(voice.identifier)
            }
        }
        .onChange(of: selection.wrappedValue) { preview.stop() }
    }

    private func previewButton(_ title: String, _ language: String, _ sample: String) -> some View {
        let playing = preview.speaking && preview.comparingModel == nil && previewLanguage == language
        return Button {
            preview.stop()
            preview.notice = nil
            if !playing {
                previewLanguage = language
                preview.toggle(sample, language: language)
            }
        } label: {
            Label(playing ? "Stop preview" : "Preview " + title, systemImage: playing ? "stop.fill" : "play.fill")
        }
    }
}
