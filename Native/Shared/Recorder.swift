import AVFoundation
import Observation

@Observable @MainActor
final class Recorder {
    enum Phase { case idle, requesting, recording, paused, processing }
    private(set) var phase = Phase.idle
    private(set) var seconds = 0
    private(set) var levels = Array(repeating: 0.0, count: 49)
    var error: String?
    var onText: ((String, SpeechLanguage, SpeechLanguage?, String?) throws -> Void)?
    let multilingualURL = Bundle.main.url(forResource: "ggml-base", withExtension: "bin")
    var translationMode = false
    var reverse = false
    var partner = SpeechLanguage.spanish
    var source: SpeechLanguage { translationMode && reverse ? partner : .english }
    var target: SpeechLanguage { reverse ? .english : partner }
    private(set) var translating = false
    private var task: SpeechTask {
        switch source { case .english: .english; case .spanish: .spanish; case .portuguese: .portuguese; case .japanese: .japanese }
    }
    private var recordingModel: URL {
        if source != .english, let multilingualURL { return multilingualURL }
        return models.selected.url
    }
    private var recordingBackend: Backend {
        if source != .english, backend == .coreML, Backend.encoder(for: recordingModel) == nil { return .cpu }
        return backend
    }
    let models = ModelLibrary()
    private let whisper = Whisper()
    private(set) var comparing = false
    var liveEnabled = UserDefaults.standard.object(forKey: "live") as? Bool ?? true {
        didSet { UserDefaults.standard.set(liveEnabled, forKey: "live") }
    }
    private(set) var live = LiveTranscript()
    private var preview: Task<Void, Never>?
    private var previewCount = 0
    var compareEngines = false { didSet { clearResults() } }
    var backend: Backend = .cpu {
        didSet {
            UserDefaults.standard.set(backend.rawValue, forKey: "backend")
            if oldValue != backend { clearResults(); Task { await whisper.unload() } }
        }
    }
    var choices: [Backend] { Backend.choices(for: models.selected.url) }

    init() {
        if let saved = UserDefaults.standard.string(forKey: "backend"),
           let choice = Backend(rawValue: saved), choices.contains(choice) { backend = choice }
    }

    private(set) var testing: String?
    private(set) var results: [(name: String, value: MeasurementResult)] = []
    private(set) var testLength = 0.0
    private(set) var lastTime: String?
    private var benchmarkTask: Task<Void, Never>?

    func select(_ model: SpeechModel) {
        guard phase == .idle, models.selected != model else { return }
        models.select(model)
        if !choices.contains(backend) { backend = .cpu }
        clearResults()
        Task { await whisper.unload() }
    }

    func releaseIfIdle() {
        if phase == .idle { Task { await whisper.unload() } }
    }

    func stopBenchmark() { benchmarkTask?.cancel() }

    func clearResults() {
        results = []
        error = nil
    }

    private func compare(_ samples: [Float]) async throws {
        testLength = Double(samples.count) / Double(MicrophoneBuffer.rate)
        defer { testing = nil }
        let runs = compareEngines
            ? choices.map { (models.selected, $0) }
            : models.installed.map { ($0, Backend.cpu) }
        for (model, mode) in runs {
            try Task.checkCancellation()
            let name = compareEngines ? mode.rawValue : model.name
            testing = name
            let value = try await whisper.benchmark(samples, model: model.url, backend: mode)
            try Task.checkCancellation()
            results.append((name, value))
        }
    }

    private func updatePreview(_ buffer: MicrophoneBuffer, count: Int) {
        guard liveEnabled, !comparing, preview == nil,
              count - previewCount >= 24000 else { return }
        previewCount = count
        let id = request
        let tail = buffer.snapshot(from: live.offset)
        let previous = live
        preview = Task {
            defer { if request == id { preview = nil } }
            // Keep the entire unconfirmed phrase if a preview fails. Finalization
            // retries it, using the CPU if an accelerator is unavailable.
            if let result = try? await previous.updating(tail, final: false, engine: whisper,
                                                        model: recordingModel, backend: recordingBackend, task: task),
               request == id, !Task.isCancelled {
                live = result
            }
        }
    }

    private var engine: AVAudioEngine?
    private var capture: MicrophoneBuffer?
    private var meter: Task<Void, Never>?
    private var request = UUID()

    func start(benchmark: Bool = false) {
        guard phase == .idle else { return }
        live = LiveTranscript()
        previewCount = 0
        comparing = benchmark
        clearResults()
        phase = .requesting
        let id = UUID()
        request = id
        Task {
            #if os(iOS)
            let granted = await AVAudioApplication.requestRecordPermission()
            #else
            let granted = await AVCaptureDevice.requestAccess(for: .audio)
            #endif
            guard request == id, phase == .requesting else { return }
            do {
                guard granted else { throw DictationError.permission }
                #if os(iOS)
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
                try session.setActive(true)
                guard session.isInputAvailable else { throw DictationError.noInput }
                #endif
                let engine = AVAudioEngine()
                let node = engine.inputNode
                let format = node.outputFormat(forBus: 0)
                let buffer = try MicrophoneBuffer(format: format)
                node.installTap(onBus: 0, bufferSize: 1024, format: nil) { audio, _ in
                    buffer.append(audio)
                }
                self.engine = engine
                capture = buffer
                engine.prepare()
                try engine.start()
                phase = .recording
                observeInput(buffer)
                if !benchmark {
                    let url = recordingModel
                    let mode = recordingBackend
                    Task { try? await whisper.prepare(url, backend: mode) }
                }
            } catch {
                cancel()
                self.error = error.localizedDescription
            }
        }
    }

    private func observeInput(_ buffer: MicrophoneBuffer) {
        meter = Task { [weak self] in
            var previous = 0
            var stalledTicks = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(65))
                guard let self, !Task.isCancelled else { return }
                guard self.phase == .recording else { stalledTicks = 0; continue }
                let reading = buffer.status()
                stalledTicks = reading.count == previous ? stalledTicks + 1 : 0
                previous = reading.count
                if reading.error != nil || reading.count >= (self.comparing ? 10 * MicrophoneBuffer.rate : MicrophoneBuffer.limit) || stalledTicks >= 35 {
                    self.finish()
                    return
                }
                self.updatePreview(buffer, count: reading.count)
                self.seconds = reading.count / MicrophoneBuffer.rate
                self.levels.removeFirst()
                self.levels.append(stalledTicks > 2 ? 0 : reading.level)
            }
        }
    }

    func pauseOrResume() {
        guard let engine else { return }
        if phase == .recording {
            engine.pause()
            phase = .paused
        } else if phase == .paused {
            do {
                try engine.start()
                error = nil
                phase = .recording
            } catch { self.error = error.localizedDescription }
        }
    }

    private func stopInput() {
        meter?.cancel()
        meter = nil
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        engine = nil
        capture = nil
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
        levels = Array(repeating: 0, count: 49)
        seconds = 0
    }

    func cancel() {
        guard phase != .processing else { return }
        request = UUID()
        preview?.cancel()
        preview = nil
        live = LiveTranscript()
        stopInput()
        comparing = false
        phase = .idle
    }

    func finish(background: Bool = false) {
        guard phase == .recording || phase == .paused, let buffer = capture else { return }
        stopInput()
        phase = .processing
        benchmarkTask = Task {
            defer {
                translating = false
                live = LiveTranscript()
                benchmarkTask = nil
                comparing = false
                phase = .idle
            }
            do {
                let samples = try buffer.take()
                if comparing {
                    try await compare(samples)
                } else {
                    let start = ContinuousClock.now
                    await preview?.value
                    var mode = background ? Backend.cpu : recordingBackend
                    let tail = Array(samples.dropFirst(live.offset))
                    let original = try await finalize(live, samples: tail, task: task, backend: &mode)
                    var english: String?
                    if source == .spanish {
                        live = original
                        translating = true
                        do {
                            // Translation uses the full audio, including phrases already
                            // committed in the source preview.
                            english = try await finalize(LiveTranscript(), samples: samples,
                                                         task: .spanishToEnglish, backend: &mode).text
                        } catch {
                            self.error = "\(source.title) saved. English translation failed. " + error.localizedDescription
                        }
                    }
                    let name = source != .english ? "Base \(source.rawValue.uppercased()) → EN" : models.selected.name
                    lastTime = "\(name) · \(mode.rawValue) · \(start.duration(to: .now).milliseconds) ms"
                    do { try onText?(original.text, source, translationMode ? target : nil, english) }
                    catch { self.error = "Could not save this note. " + error.localizedDescription }
                }
            } catch is CancellationError {
                return
            } catch { self.error = error.localizedDescription }
        }
    }

    private func finalize(_ transcript: LiveTranscript, samples: [Float], task: SpeechTask,
                          backend mode: inout Backend) async throws -> LiveTranscript {
        do {
            return try await transcript.updating(samples, final: true, engine: whisper,
                                                  model: recordingModel, backend: mode, task: task)
        } catch let problem as DictationError where mode != .cpu && (problem == .model || problem == .inference) {
            mode = .cpu
            return try await transcript.updating(samples, final: true, engine: whisper,
                                                  model: recordingModel, backend: mode, task: task)
        }
    }
}
