import VoiceKit
import SwiftUI
import SwiftData

#if os(macOS) && canImport(MLXAudioTTS)
@main enum ExperimentEntry {
    @MainActor static func main() async {
        if ProcessInfo.processInfo.arguments.contains("MLXTimingTest") {
            await MLXExperiment.benchmark()
        } else {
            LocalWhisperApp.main()
        }
    }
}
#else
@main enum StandardEntry { @MainActor static func main() { LocalWhisperApp.main() } }
#endif
struct LocalWhisperApp: App {
    var body: some Scene {
        #if os(macOS)
        Window("Local Whisper", id: "main") {
            DictationView()
        }
        .modelContainer(for: Note.self)
        #else
        WindowGroup("Local Whisper") {
            DictationView()
                #if canImport(MLXAudioTTS)
                .task {
                    if ProcessInfo.processInfo.arguments.contains("PhononStreamTest") { await Phonon.benchmark() }
                    if ProcessInfo.processInfo.arguments.contains("MLXTimingTest") { await MLXExperiment.benchmark() }
                }
                #endif
                .task {
                    if ProcessInfo.processInfo.arguments.contains("PocketTimingTest") {
                        await Self.timeEnglish()
                    }
                }
        }
        .modelContainer(for: Note.self)
        #endif
    }
}

#if os(iOS)
extension LocalWhisperApp {
    // Launch argument for silent device checks. No microphone or user notes.
    @MainActor static func timeEnglish() async {
        let url = URL.cachesDirectory.appending(path: "PocketTiming.txt")
        var report = Date.now.ISO8601Format() + "\n"
        for model in EnglishModel.playbackModels {
            do {
                if !model.installed && model.hasFiles && (model == .small || model == .medium) {
                    try await model.install { _ in }
                }
                guard model.installed else {
                    report += model.rawValue + " missing\n"
                    continue
                }
                for _ in 0..<2 {
                    let output = PocketAudio()
                    defer { output.stop() }
                    let start = ContinuousClock.now
                    output.onStart = { result in
                        report += "\(model.rawValue) player start \(start.duration(to: .now)) load \(result.load) generate \(result.synthesis) audio \(result.samples.count / 24) ms replay \(result.replay)\n"
                    }
                    try await output.play(EnglishSample.phrase, pack: .english, voice: "alba", english: model, comparison: true, silentTest: true)
                }
            } catch { report += model.rawValue + " " + error.localizedDescription + "\n" }
            try? report.write(to: url, atomically: true, encoding: .utf8)
        }
        try? report.write(to: url, atomically: true, encoding: .utf8)
    }
}
#endif
