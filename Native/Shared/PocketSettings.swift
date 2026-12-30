import AVFoundation
import SwiftUI
import VoiceKit

@MainActor @Observable
final class PocketSetup {
    var job: Task<Void, Never>?
    var status = ""
    var progress = 0.0
    var error: String?
    var installed = VoicePack.allCases.filter(\.installed)
    var englishModels = EnglishModel.playbackModels.filter(\.installed)
    var profiles = Pocket.clonedPacks
    var busy: Bool { job != nil }
    var recording = false

    func run(_ operation: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        PocketRenderer.shared.clear()
        error = nil
        progress = 0
        job = Task {
            do { try await operation() }
            catch { if !Task.isCancelled { self.error = error.localizedDescription } }
            installed = VoicePack.allCases.filter(\.installed)
            englishModels = EnglishModel.playbackModels.filter(\.installed)
            profiles = Pocket.clonedPacks
            status = ""
            recording = false
            job = nil
        }
    }

    func install(_ pack: VoicePack) {
        run {
            self.status = "Installing " + pack.title + "…"
            try await Pocket.install(pack) { value in
                Task { @MainActor in self.progress = value }
            }
        }
    }

    func record(completed: @escaping () -> Void) {
        run {
            self.status = "Preparing microphone…"
            let samples = try await self.sample()
            try Task.checkCancellation()
            guard samples.count >= 72_000, samples.contains(where: { abs($0) > 0.015 }) else {
                throw DictationError.noInput
            }
            self.status = "Preparing My Voice…"
            self.progress = 0
            try await Pocket.clone(samples: samples)
            try Task.checkCancellation()
            completed()
        }
    }

    private func sample() async throws -> [Float] {
        #if os(iOS)
        guard await AVAudioApplication.requestRecordPermission() else { throw DictationError.permission }
        try Task.checkCancellation()
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
        try session.setActive(true)
        defer { try? session.setActive(false, options: .notifyOthersOnDeactivation) }
        #else
        guard await AVCaptureDevice.requestAccess(for: .audio) else { throw DictationError.permission }
        #endif
        try Task.checkCancellation()
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        let buffer = try MicrophoneBuffer(format: format, rate: 24_000)
        input.installTap(onBus: 0, bufferSize: 1024, format: nil) { audio, _ in buffer.append(audio) }
        defer { engine.stop(); input.removeTap(onBus: 0); recording = false }
        try engine.start()
        recording = true
        let start = ContinuousClock.now
        while true {
            try await Task.sleep(for: .milliseconds(80))
            let state = buffer.status()
            if let error = state.error { throw error }
            if state.count >= 240_000 { break }
            guard start.duration(to: .now) < .seconds(13) else { throw DictationError.noInput }
            progress = Double(state.count) / 240_000
            status = "Recording · \(10 - state.count / 24_000) seconds left"
        }
        return Array(try buffer.take().prefix(240_000))
    }
}

struct PocketSettings: View {
    @Binding var engine: SpeechEngine
    @AppStorage("voice.englishModel") private var selection = SpeechEngine.preset.englishModel
    @State private var removingEnglish: EnglishModel?
    @AppStorage("voice.preset.en") private var english = "alba"
    @AppStorage("voice.preset.es") private var spanish = "lola"
    @State private var deleting = false
    @State private var consent = false
    @State private var removing: VoicePack?
    let preview: ReadAloud
    let setup: PocketSetup

    var body: some View {
        if engine == .preset {
            packs
        } else if engine == .personal {
            cloningPacks
            myVoice
        }
        if let error = setup.error {
            Section { Text(error).font(.callout).foregroundStyle(.red) }
        }
    }

    @ViewBuilder private var packs: some View {
        Section {
            if let first = setup.englishModels.first {
                Picker("Voice", selection: $english) {
                    ForEach(first.presets, id: \.self) { voice in
                        Text(voice.replacingOccurrences(of: "_", with: " ").capitalized).tag(voice)
                    }
                }.disabled(setup.busy).onChange(of: english) {
                    preview.stop()
                    preview.notice = nil
                    preview.measurements.removeAll()
                }
            }
            ForEach(EnglishModel.playbackModels.filter(\.supported), id: \.self) { model in
                englishRow(model)
            }
            if setup.busy { activity }
            Text(EnglishSample.phrase).font(.callout).foregroundStyle(.secondary)
        } header: { Text("English models") } footer: {
            Text("Tap a model to select it. Play compares the same sentence without changing your selection. The first load may take longer. If neither is installed, Apple reads English.")
        }
        .confirmationDialog("Remove this English model?", isPresented: Binding(
            get: { removingEnglish != nil }, set: { if !$0 { removingEnglish = nil } }
        ), presenting: removingEnglish) { model in
            Button("Remove " + model.rawValue, role: .destructive) {
                setup.run {
                    try model.remove()
                    preview.measurements[model] = nil
                    selection = SpeechEngine.preset.englishModel
                }
            }
        }
        Section {
            spanishRow
        } header: { Text("Spanish") } footer: {
            Text("Downloads come from Hugging Face. Use Wi-Fi and keep this screen open.")
        }
        .confirmationDialog("Remove the downloaded voice pack?", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }
        ), presenting: removing) { pack in
            Button("Remove " + pack.title, role: .destructive) {
                setup.run { try Pocket.remove(pack) }
            }
        }
    }

    private func englishRow(_ model: EnglishModel) -> some View {
        let installed = setup.englishModels.contains(model)
        let selected = installed && EnglishModel.playbackSelection(selection.rawValue) == model
        let playing = preview.comparingModel == model
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Button {
                    preview.stop()
                    preview.notice = nil
                    selection = model
                    PocketRenderer.shared.prepare(.english, english: model)
                } label: {
                    HStack {
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        VStack(alignment: .leading) {
                            Text(model.rawValue).font(.headline).foregroundStyle(.primary)
                            Text(model.size).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }.contentShape(Rectangle())
                }.disabled(!installed).accessibilityAddTraits(selected ? .isSelected : [])
                if installed {
                    Button {
                        preview.stop()
                        preview.notice = nil
                        if !playing { preview.toggle(EnglishSample.phrase, language: "en-US", compare: model) }
                    } label: {
                        Image(systemName: playing ? "stop.circle.fill" : "play.circle")
                            .font(.title2).frame(width: 44, height: 44)
                    }.accessibilityLabel((playing ? "Stop " : "Preview ") + model.rawValue)
                } else {
                    Button("Download") {
                        setup.run {
                            setup.status = "Installing " + model.rawValue + "…"
                            try await model.install { value in
                                Task { @MainActor in setup.progress = value }
                            }
                        }
                    }.disabled(preview.speaking)
                }
                if model.hasFiles {
                    Button(role: .destructive) { removingEnglish = model } label: {
                        Image(systemName: "trash").frame(width: 36, height: 44)
                    }.accessibilityLabel("Remove " + model.rawValue).disabled(preview.speaking)
                }
            }.buttonStyle(.borderless).disabled(setup.busy)
            if let timing = preview.measurements[model] {
                Text(timing).font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
        }
    }

    private var cloningPacks: some View {
        Section {
            ForEach(VoicePack.allCases, id: \.self) { pack in
                HStack {
                    Text(pack == .english ? "English · 100M · 470 MB" : "Spanish · 1.7 GB")
                    Spacer()
                    if setup.installed.contains(pack) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Button("Download") { setup.install(pack) }
                    }
                    if pack.hasFiles {
                        Button(role: .destructive) { removing = pack } label: { Image(systemName: "trash") }
                            .accessibilityLabel("Remove " + pack.title)
                    }
                }.buttonStyle(.borderless).disabled(setup.busy || preview.speaking)
            }
        } header: { Text("Voice cloning packs") } footer: {
            Text("English My Voice requires 100M for recording and playback. Spanish shares its pack with Pocket. Removing a pack keeps your saved profile.")
        }
        .confirmationDialog("Remove this pack and use Apple until you download it again?", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }
        ), presenting: removing) { pack in
            Button("Remove " + pack.title, role: .destructive) {
                setup.run { try Pocket.remove(pack) }
            }
        }
    }

    private var myVoice: some View {
        Section {
            if setup.installed.isEmpty {
                Text("Download a voice cloning pack above to record.")
            } else {
                LabeledContent("Ready to record", value: setup.installed.map(\.title).joined(separator: ", "))
            }
            if !setup.profiles.isEmpty {
                Label("Recorded for " + setup.profiles.map(\.title).joined(separator: ", "), systemImage: "checkmark.circle")
            }
            if !setup.installed.isEmpty && (setup.recording || !setup.busy) {
                Text("“It’s a beautiful morning. I’m walking down to the park, stopping for a cup of coffee, and meeting a friend by the lake.”")
                    .foregroundStyle(.secondary)
            }
            if setup.busy {
                activity
            } else {
                Button {
                    consent = true
                } label: {
                    Label(setup.profiles.isEmpty ? "Record my voice · 10 sec" : "Re-record my voice · 10 sec", systemImage: "mic")
                }.disabled(setup.busy || setup.installed.isEmpty || preview.speaking)
                if Pocket.hasProfile {
                    Button("Delete My Voice", role: .destructive) { deleting = true }
                        .disabled(setup.busy || preview.speaking)
                }
            }
        } header: { Text("My Voice") } footer: {
            Text("Read the passage aloud in English. The first recording may download extra files. Only the voice profiles are saved on this device, excluded from backups. Re-record to replace all profiles.")
        }
        .confirmationDialog("Create synthetic speech using your voice?", isPresented: $consent, titleVisibility: .visible) {
            Button("Record my own voice") { setup.record { engine = .personal } }
        } message: { Text("Use only your own voice. Recording starts immediately and stops after 10 seconds.") }
        .confirmationDialog("Permanently delete all My Voice profiles?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Delete My Voice", role: .destructive) {
                setup.run {
                    try Pocket.deleteProfile()
                    if engine == .personal { engine = .apple }
                }
            }
        }
    }

    private var activity: some View {
        VStack(alignment: .leading) {
            Text(setup.status).font(.headline)
            if setup.progress > 0 { ProgressView(value: setup.progress) }
            else { ProgressView() }
            Button("Cancel", role: .cancel) { setup.job?.cancel() }
        }
    }

    private var spanishRow: some View {
        let pack = VoicePack.spanish
        let installed = setup.installed.contains(pack)
        return Group {
            HStack {
                Text("Spanish · 1.7 GB")
                Spacer()
                if installed {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                } else {
                    Button("Download") { setup.install(pack) }
                }
                if pack.hasFiles {
                    Button(role: .destructive) { removing = pack } label: { Image(systemName: "trash") }
                        .accessibilityLabel("Remove Spanish")
                }
            }.buttonStyle(.borderless).disabled(setup.busy || preview.speaking)
            if installed {
                Picker("Spanish preset", selection: $spanish) {
                    ForEach(pack.presets, id: \.self) { name in
                        Text(name.replacingOccurrences(of: "_", with: " ").capitalized).tag(name)
                    }
                }.disabled(setup.busy).onChange(of: spanish) { preview.stop() }
            }
        }
    }
}

enum EnglishSample {
    static let phrase = "It's a beautiful morning. Shall we walk through the park and meet our friends for coffee?"
}
