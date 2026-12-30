import AVFoundation
import Foundation
import Metal

enum SpeechTask {
    case english, spanish, spanishToEnglish, japanese, japaneseToEnglish, portuguese

    var language: String {
        switch self {
        case .english: "en"
        case .spanish, .spanishToEnglish: "es"
        case .portuguese: "pt"
        case .japanese, .japaneseToEnglish: "ja"
        }
    }
}

enum Backend: String, CaseIterable, Identifiable {
    case cpu = "CPU"
    case metal = "Metal"
    case coreML = "Core ML"
    var id: String { rawValue }

    static func encoder(for model: URL, directory: URL? = Bundle.main.resourceURL) -> URL? {
        let name: String
        switch model.lastPathComponent {
        case "base.bin", "ggml-base.en.bin": name = "base.en"
        case "ggml-tiny.en.bin": name = "tiny.en"
        case "ggml-base.bin": name = "base"
        default: return nil
        }
        guard let path = directory?.appendingPathComponent("ggml-\(name)-encoder.mlmodelc"),
              FileManager.default.fileExists(atPath: path.path) else { return nil }
        return path
    }

    static func choices(for model: URL, directory: URL? = Bundle.main.resourceURL) -> [Backend] {
        var choices: [Backend] = [.cpu]
        #if !targetEnvironment(simulator)
        if MTLCreateSystemDefaultDevice() != nil { choices.append(.metal) }
        if encoder(for: model, directory: directory) != nil { choices.append(.coreML) }
        #endif
        return choices
    }
}

enum DictationError: String, LocalizedError {
    case permission = "Allow microphone access in Settings to record a note."
    case recording = "The microphone could not start. Check your audio input and try again."
    case model = "This model could not load. Select Base or download the model again."
    case noInput = "No microphone audio arrived. Check your input and try again."
    case format = "The microphone format changed or could not be converted. Reconnect your audio device and retry."
    case audio = "Record a little more speech before finishing."
    case inference = "Whisper could not transcribe this recording."
    case silence = "No speech detected. Try recording again."
    var errorDescription: String? { rawValue }
}

// A single actor owns both the context and its reusable decoder state.
actor Whisper {
    private var context: OpaquePointer?
    deinit { if let context { whisper_free(context) } }

    private var loaded: URL?
    private var activeBackend: Backend = .cpu
    private let encoders: URL?
    init(encoders: URL? = Bundle.main.resourceURL) { self.encoders = encoders }

    func unload() {
        if let context { whisper_free(context) }
        context = nil
        loaded = nil
    }

    func prepare(_ model: URL, backend: Backend = .cpu) throws {
        guard loaded != model || activeBackend != backend else { return }
        // Release the previous workspace before allocating a larger model.
        unload()
        guard FileManager.default.fileExists(atPath: model.path) else { throw DictationError.model }
        if backend == .coreML {
            guard let encoder = Backend.encoder(for: model, directory: encoders) else { throw DictationError.model }
            context = lw_init_encoder(model.path, encoder.path)
        } else {
            var config = whisper_context_default_params()
            config.use_gpu = backend == .metal
            context = whisper_init_from_file_with_params(model.path, config)
        }
        guard context != nil else { throw DictationError.model }
        loaded = model
        activeBackend = backend
    }

    func benchmark(_ samples: [Float], model: URL, backend: Backend = .cpu) throws -> MeasurementResult {
        unload()
        defer { unload() }
        try Task.checkCancellation()
        let start = ContinuousClock.now
        try prepare(model, backend: backend)
        let loadTime = start.duration(to: .now)
        try Task.checkCancellation()
        let transcript = try transcribe(samples, model: model, backend: backend)
        var times = [Duration]()
        for _ in 0..<3 {
            try Task.checkCancellation()
            let begin = ContinuousClock.now
            _ = try transcribe(samples, model: model, backend: backend)
            times.append(begin.duration(to: .now))
        }
        return MeasurementResult(text: transcript, load: loadTime, inference: times.sorted()[1])
    }

    func transcribe(_ samples: [Float], model: URL, backend: Backend = .cpu, task: SpeechTask = .english) throws -> String {
        guard !samples.isEmpty else { throw DictationError.noInput }
        guard samples.count >= 4800 else { throw DictationError.audio }
        guard samples.count <= MicrophoneBuffer.limit else { throw DictationError.format }
        guard samples.contains(where: { abs($0) > 0.00001 }) else { throw DictationError.noInput }
        // Avoid rejecting quiet speech just because a long note contains pauses.
        let audible = stride(from: 0, to: samples.count, by: 1600).contains { start in
            let window = samples[start..<min(start + 1600, samples.count)]
            return window.reduce(Float.zero) { $0 + $1 * $1 } > Float(window.count) * 0.000001
        }
        guard audible else { throw DictationError.silence }

        try prepare(model, backend: backend)
        guard let context else { throw DictationError.model }
        var p = whisper_full_default_params(WHISPER_SAMPLING_GREEDY)
        p.n_threads = Int32(min(4, ProcessInfo.processInfo.activeProcessorCount))
        p.no_context = true
        p.no_timestamps = true
        p.print_progress = false
        p.print_realtime = false
        p.print_timestamps = false
        p.suppress_blank = true
        guard task == .english || whisper_is_multilingual(context) != 0 else { throw DictationError.model }
        p.translate = task == .spanishToEnglish || task == .japaneseToEnglish
        let status = task.language.withCString { language in
            p.language = language
            return whisper_full(context, p, samples, Int32(samples.count))
        }
        guard status == 0 else { throw DictationError.inference }
        var text = ""
        for i in 0..<whisper_full_n_segments(context) {
            if let segment = whisper_full_get_segment_text(context, i) {
                text += String(cString: segment)
            }
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw DictationError.silence }
        return text
    }
}

struct MeasurementResult {
    let text: String
    let load: Duration
    let inference: Duration
}

extension Duration {
    var milliseconds: Int {
        Int(components.seconds * 1000 + components.attoseconds / 1_000_000_000_000_000)
    }
}
