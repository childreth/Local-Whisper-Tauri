import SwiftUI

struct ModelSettings: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var recorder: Recorder
    @State private var deleting: SpeechModel?
    private var library: ModelLibrary { recorder.models }
    private var busy: Bool { recorder.phase != .idle }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        VoiceSettings()
                    } label: {
                        Label("Voice & Playback", systemImage: "speaker.wave.2")
                    }.disabled(busy)
                }
                #if canImport(MLXAudioTTS)
                Section {
                    ForEach(SpeechLanguage.allCases, id: \.self) { language in
                        PhononVoiceLink(language: language)
                    }
                } header: {
                    Text("Phonon voices · \(PhononVoice.catalog.count)")
                }
                #endif
                Section {
                    ForEach(SpeechModel.allCases) { model in
                        row(model)
                    }
                    if let error = library.error {
                        Text(error).foregroundStyle(.red)
                    }
                } header: {
                    Text("English dictation models")
                } footer: {
                    Text("Base is included. Other models download once from Hugging Face. Tap an installed model to use it offline.")
                }
                if #available(iOS 18, macOS 15, *) {
                    Section("Apple Translation") {
                        LanguageSetup(language: .spanish)
                        LanguageSetup(language: .japanese)
                        LanguageSetup(language: .portuguese)
                        Text("Tap the language name in Translate to choose Spanish, Japanese or Portuguese. Download the languages once to use it offline.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if recorder.multilingualURL != nil {
                    Section("Spanish, Japanese or Portuguese → English") {
                        LabeledContent("Base multilingual", value: "Included")
                        Text("Swap languages in Translate to speak Spanish, Japanese or Portuguese. Japanese and Portuguese use Apple Translation after transcription.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Section("Performance") {
                    Picker("Engine", selection: $recorder.backend) {
                        ForEach(recorder.choices) { mode in Text(mode.rawValue).tag(mode) }
                    }.disabled(busy)
                    Toggle("Live transcription", isOn: $recorder.liveEnabled).disabled(busy)
                    Text("Core ML supports Tiny and Base on compatible devices. Live text updates as you speak and may change until a pause.")
                        .font(.caption).foregroundStyle(.secondary)
                    LabeledContent("Model storage", value: library.installed.reduce(recorder.multilingualURL == nil ? Int64.zero : 147951465) { $0 + $1.bytes }.formatted(.byteCount(style: .file)))
                    if let last = recorder.lastTime {
                        LabeledContent("Last dictation", value: last)
                    }
                }
                benchmark
            }
            .formStyle(.grouped)
            .navigationTitle("Settings")
            #if os(macOS)
            .toolbar { Button("Done") { dismiss() }.disabled(busy) }
            #endif
            .interactiveDismissDisabled(busy)
            .onDisappear { library.error = nil }
            .confirmationDialog("Remove downloaded model?", isPresented: Binding(
                get: { deleting != nil }, set: { if !$0 { deleting = nil } }
            ), titleVisibility: .visible, presenting: deleting) { model in
                Button("Remove \(model.name)", role: .destructive) { library.remove(model) }
            }
        }
        .onDisappear {
            if recorder.comparing {
                if recorder.phase == .processing { recorder.stopBenchmark() }
                else { recorder.cancel() }
            }
            recorder.clearResults()
        }
        #if os(macOS)
        .frame(width: 480, height: 570)
        #endif
    }

    private func row(_ model: SpeechModel) -> some View {
        let installed = library.installed.contains(model)
        let selected = library.selected == model
        let fetching = library.downloading == model
        return HStack {
            Button {
                if installed { recorder.select(model) }
                else { library.download(model) }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: selected ? "checkmark.circle.fill" : installed ? "circle" : "arrow.down.circle")
                        .font(.title2).foregroundStyle(selected || !installed ? Color.indigo : Color.secondary)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(model.name).font(.headline)
                        Text(model.bytes.formatted(.byteCount(style: .file)) + (model == .base ? " · Included" : installed ? " · Downloaded" : ""))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
                .disabled(busy || (!installed && library.downloading != nil))
                .accessibilityLabel("\(installed ? "Use" : "Download") \(model.name)")
                .accessibilityAddTraits(selected ? .isSelected : [])
            if fetching {
                VStack {
                    ProgressView(value: library.progress).progressViewStyle(.linear)
                    Text(library.progress, format: .percent.precision(.fractionLength(0))).font(.caption)
                }.frame(width: 58)
                Button { library.cancel() } label: {
                    Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                }.accessibilityLabel("Cancel download").buttonStyle(.borderless)
            } else if model != .base, installed, !selected {
                Button { deleting = model } label: {
                    Image(systemName: "trash").foregroundStyle(.secondary).frame(width: 44, height: 44)
                }.accessibilityLabel("Remove \(model.name)").buttonStyle(.borderless).disabled(busy)
            }
        }.frame(minHeight: 48)
    }

    private var benchmark: some View {
        Section {
            Picker("Compare", selection: $recorder.compareEngines) {
                Text("Models").tag(false)
                Text("Engines").tag(true)
            }.pickerStyle(.segmented).disabled(busy)
            Text(recorder.compareEngines ? "Testing \(library.selected.name) on each available engine." : "Testing installed models on CPU.")
                .font(.caption).foregroundStyle(.secondary)
            switch recorder.phase {
            case .idle:
                Button { recorder.start(benchmark: true) } label: {
                    Label("Record test phrase", systemImage: "mic")
                }.disabled(library.downloading != nil)
            case .requesting:
                ProgressView("Starting microphone…")
            case .recording, .paused:
                HStack {
                    Button("Finish & compare") { recorder.finish() }
                    Spacer()
                    Text("\(recorder.seconds) / 10 s").monospacedDigit()
                    Button("Cancel") { recorder.cancel() }
                }.buttonStyle(.borderless)
            case .processing:
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Testing \(recorder.testing ?? "models")…")
                    Spacer()
                    Button("Stop") { recorder.stopBenchmark() }
                }
            }
            if let error = recorder.error { Text(error).foregroundStyle(.red) }
            if !recorder.results.isEmpty {
                Text(String(format: "%.1f seconds of audio", recorder.testLength)).font(.subheadline)
                ForEach(recorder.results, id: \.name) { item in
                    let result = item.value
                        VStack(alignment: .leading, spacing: 5) {
                            LabeledContent(item.name, value: "\(result.inference.milliseconds) ms").font(.headline)
                            Text("Model load · \(result.load.milliseconds) ms").font(.caption).foregroundStyle(.secondary)
                            Text(result.text)
                        }
                }
            }
        } header: {
            Text("English benchmark")
        } footer: {
            Text("Speak for up to 10 seconds. All runs use the same clip. Times show the median of three runs after warm-up. Test audio stays in memory and transcripts are excluded from history.")
        }
    }
}
