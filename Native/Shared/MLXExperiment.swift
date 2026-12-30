#if canImport(MLXAudioTTS)
import SwiftUI
import MLXAudioTTS
import MLX
import VoiceKit

private enum Trial: String, CaseIterable, Sendable {
    case phonon = "Phonon 31M · English"
    case english = "Phonon 40M · English"
    case portuguese = "Phonon 40M · Portuguese"
    case japanese = "Phonon 40M · Japanese"
    case spanish = "Phonon 40M · Spanish"

    var language: SpeechLanguage {
        switch self {
        case .portuguese: .portuguese
        case .japanese: .japanese
        case .spanish: .spanish
        default: .english
        }
    }

    var folder: String {
        switch self {
        case .phonon: "phonon"
        case .english: "phonon40-en"
        case .portuguese: "phonon40-pt"
        case .japanese: "phonon40-ja"
        case .spanish: "phonon40-es"
        }
    }

    var directory: URL? {
        Bundle.main.resourceURL?.appending(path: "MLXModels").appending(path: folder)
    }
    var installed: Bool {
        guard let directory else { return false }
        return FileManager.default.fileExists(atPath: directory.appending(path: "model.safetensors").path)
    }
}

private actor MLXRunner {
    private var current: String?
    private var model: PocketTTSModel?

    func render(_ trial: Trial) async throws -> ([Float], String) {
        guard trial.installed, let directory = trial.directory else { throw CocoaError(.fileNoSuchFile) }
        let start = ContinuousClock.now
        if current != trial.folder {
            model = nil
            Memory.clearCache()
            model = try await PocketTTSModel.fromModelDirectory(directory)
            current = trial.folder
        }
        guard let model, model.sampleRate == 24_000 else { throw DictationError.format }
        try Task.checkCancellation()
        let loaded = ContinuousClock.now
        var parameters = model.defaultGenerationParameters
        parameters.maxTokens = 180
        let ready = ContinuousClock.now
        let text = Phonon.synthesisText(Phonon.sample(trial.language), language: trial.language)
        let result = try await model.generate(text: text, voice: nil, generationParameters: parameters)
        let pcm = result.asArray(Float.self)
        guard pcm.count > 6000, pcm.allSatisfy(\.isFinite), pcm.contains(where: { abs($0) > 0.01 }) else {
            throw DictationError.noInput
        }
        func ms(_ duration: Duration) -> String {
            duration.formatted(.units(allowed: [.milliseconds], fractionalPart: .hide))
        }
        let done = ContinuousClock.now
        return (pcm, "Load \(ms(start.duration(to: loaded))) · Generate \(ms(ready.duration(to: done))) · Audio \(pcm.count / 24) ms")
    }
}

struct MLXExperiment: View {
    @State private var runner = MLXRunner()
    @State private var results: [Trial: String] = [:]
    @State private var active: Trial?
    @State private var task: Task<Void, Never>?
    @State private var output: PocketAudio?
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Form {
            Section {
                ForEach(Trial.allCases, id: \.self) { trial in
                    VStack(alignment: .leading, spacing: 5) {
                        Button {
                            if active == trial { stop() } else { play(trial) }
                        } label: {
                            Label(trial.rawValue, systemImage: active == trial ? "stop.circle.fill" : "play.circle")
                        }.disabled(!trial.installed || (active != nil && active != trial))
                        if let message = results[trial] {
                            Text(message).font(.caption).foregroundStyle(.secondary)
                        } else if !trial.installed {
                            Text("Requires model access and a new test build.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            } header: { Text("MLX · Speech tests") } footer: {
                Text("Phonon 40M streams speech. Phonon 31M generates the full sentence. Tests leave your default voice unchanged.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("MLX experiments")
        .onDisappear { stop() }
        .onChange(of: phase) { if phase != .active { stop() } }
    }

    private func stop() {
        task?.cancel()
        if let output { Phonon.shared.cancel(output) }
        output?.stop()
        output = nil
        task = nil
        active = nil
    }

    private func play(_ trial: Trial) {
        active = trial
        results[trial] = "Preparing…"
        task = Task {
            do {
                let audio = PocketAudio()
                output = audio
                if trial != .phonon {
                    let phrase = Phonon.sample(trial.language)
                    try await Phonon.shared.play(phrase, language: trial.language, output: audio) { total, load in
                        results[trial] = Phonon.timing(total, load)
                    }
                } else {
                    let (pcm, timing) = try await runner.render(trial)
                    try Task.checkCancellation()
                    results[trial] = timing
                    try await audio.playSamples(pcm, silentTest: false) {}
                }
            } catch {
                if !Task.isCancelled { results[trial] = error.localizedDescription }
            }
            if !Task.isCancelled { stop() }
        }
    }

    @MainActor static func benchmark() async {
        let report = URL.cachesDirectory.appending(path: "MLXTiming.txt")
        let runner = MLXRunner()
        var lines = Date.now.ISO8601Format() + "\n"
        for trial in Trial.allCases where trial.installed {
            for _ in 0..<2 {
                do {
                    let (_, timing) = try await runner.render(trial)
                    lines += trial.rawValue + " " + timing + "\n"
                } catch { lines += trial.rawValue + " " + error.localizedDescription + "\n"; break }
                try? lines.write(to: report, atomically: true, encoding: .utf8)
            }
            try? lines.write(to: report, atomically: true, encoding: .utf8)
        }
        #if os(macOS)
        print(lines)
        exit(0)
        #endif
    }
}
#endif
