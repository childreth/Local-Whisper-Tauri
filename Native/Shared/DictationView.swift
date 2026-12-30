import VoiceKit
import SwiftUI
import SwiftData

private let ink = Color(red: 0.38, green: 0.30, blue: 0.91)

struct DictationView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scene
    @State private var recorder = Recorder()
    @State private var settings = false
    @State private var newTranslation: Note?
    @State private var speaker = ReadAloud()
    @State private var history = false
    @State private var current: Note?
    @ScaledMetric private var diameter = 84.0

    private var active: Bool { recorder.phase == .recording || recorder.phase == .paused }
    private var idle: Bool { recorder.phase == .idle }

    private var languageMenu: some View {
        Menu {
            ForEach(SpeechLanguage.allCases.filter { $0 != .english }, id: \.self) { language in
                Button {
                    guard recorder.partner != language else { return }
                    recorder.partner = language
                    prepareForLanguageChange()
                    if !recorder.reverse, let current, current.source == .english {
                        let previous = current.targetLanguage
                        current.targetLanguage = language.rawValue
                        do {
                            try context.save()
                            newTranslation = current
                        } catch {
                            current.targetLanguage = previous
                            if let previous, let partner = SpeechLanguage(rawValue: previous) { recorder.partner = partner }
                            recorder.error = error.localizedDescription
                        }
                    }
                } label: {
                    if recorder.partner == language { Label(language.title, systemImage: "checkmark") }
                    else { Text(language.title) }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(recorder.partner.title)
                Image(systemName: "chevron.down").font(.caption)
            }
        }.disabled(!idle)
    }

    private enum Destination { case dictate, translate, history, settings }
    @State private var tab = Destination.dictate

    private func switchTab(_ destination: Destination) {
        guard idle, destination != tab else { return }
        speaker.stop()
        if destination == .settings { recorder.clearResults() }
        if destination == .dictate || destination == .translate {
            let translating = destination == .translate
            if recorder.translationMode != translating {
                resetResult()
                recorder.translationMode = translating
                if #available(iOS 18, macOS 15, *) { recorder.reverse = false }
                else { recorder.reverse = true }
            }
        } else { newTranslation = nil }
        tab = destination
    }

    var body: some View {
        Group {
            #if os(iOS)
            TabView(selection: Binding(get: { tab }, set: switchTab)) {
                recordingScreen(for: .dictate)
                    .tabItem { Label("Dictate", systemImage: "mic") }.tag(Destination.dictate)
                recordingScreen(for: .translate)
                    .tabItem { Label("Translate", systemImage: "character.bubble") }.tag(Destination.translate)
                History(current: $current) { note in
                    switchTab(note.targetLanguage == nil ? .dictate : .translate)
                    if note.targetLanguage != nil {
                        recorder.reverse = note.source != .english
                        recorder.partner = recorder.reverse ? note.source : note.target
                    }
                    current = note
                }
                .tabItem { Label("History", systemImage: "clock") }.tag(Destination.history)
                ModelSettings(recorder: recorder)
                    .tabItem { Label("Settings", systemImage: "gearshape") }.tag(Destination.settings)
            }.tint(ink)
            #else
            recording
            #endif
        }
        .onChange(of: current?.translatedText) { _, translation in
            guard let current, current === newTranslation, let translation,
                  scene == .active, !settings, !history, tab != .settings, tab != .history,
                  UserDefaults.standard.bool(forKey: "voice.autoplay") else { return }
            speaker.stop()
            speaker.toggle(translation, language: current.target.locale)
        }
        .onChange(of: recorder.phase) {
            guard recorder.phase == .recording, recorder.translationMode, !recorder.comparing else { return }
            let defaults = UserDefaults.standard
            let engine = SpeechEngine(rawValue: defaults.string(forKey: "voice.engine") ?? "") ?? .apple
            #if canImport(MLXAudioTTS)
            if engine == .phonon {
                Phonon.shared.prepare(recorder.target)
                return
            }
            #endif
            guard let target = VoicePack(locale: recorder.target.locale) else { return }
            if engine != .apple && (engine != .personal || Pocket.clonedPacks.contains(target)) {
                PocketRenderer.shared.prepare(target, english: engine.englishModel)
            }
        }
        #if os(iOS)
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            PocketRenderer.shared.clear()
            #if canImport(MLXAudioTTS)
            Phonon.shared.clear()
            #endif
        }
        #endif
        .onChange(of: scene, initial: true) { _, phase in
            if phase == .active, !settings, !speaker.speaking,
               !ProcessInfo.processInfo.arguments.contains("PocketTimingTest"),
               let selection = UserDefaults.standard.string(forKey: "voice.engine"),
               SpeechEngine(rawValue: selection) == .preset, SpeechEngine.preset.englishModel != .full {
                PocketRenderer.shared.prepare(.english, english: SpeechEngine.preset.englishModel)
            }
            guard phase == .background else { return }
            speaker.stop()
            PocketRenderer.shared.clear()
            #if canImport(MLXAudioTTS)
            Phonon.shared.clear()
            #endif
            recorder.releaseIfIdle()
            if recorder.comparing {
                if recorder.phase == .processing { recorder.stopBenchmark() }
                else { recorder.cancel() }
            } else if active { recorder.finish(background: true) }
            else if recorder.phase == .requesting { recorder.cancel() }
        }
        .onAppear {
            recorder.onText = { [context, $current, $newTranslation] text, source, target, translation in
                let note = Note(text, source: source, target: target, translation: translation)
                context.insert(note)
                $newTranslation.wrappedValue = target != nil ? note : nil
                $current.wrappedValue = note
                try context.save()
            }
        }
    }
    private func recordingScreen(for destination: Destination) -> some View {
        // Keep the tab's root present while its recording controls are inactive.
        ZStack {
            if tab == destination {
                if #available(iOS 18, macOS 15, *) { recording }
                else if destination == .translate && recorder.multilingualURL == nil {
                    ContentUnavailableView("Translation unavailable", systemImage: "character.bubble")
                } else { recording }
            }
        }
    }

    private var recording: some View {
        VStack(spacing: 18) {
            HStack {
                Image(systemName: "waveform").foregroundStyle(ink).font(.title2.bold())
                Text("Local Whisper").font(.headline)
                Spacer()
                #if os(macOS)
                Button { speaker.stop(); newTranslation = nil; history = true } label: {
                    Image(systemName: "clock.arrow.circlepath").font(.title2).frame(width: 44, height: 44)
                }.accessibilityLabel("History").disabled(!idle)
                Button {
                    speaker.stop()
                    recorder.clearResults()
                    settings = true
                } label: {
                    Image(systemName: "gearshape").font(.title2).frame(width: 44, height: 44)
                }.accessibilityLabel("Settings").disabled(!idle)
                #endif
            }
            if #available(iOS 18, macOS 15, *) {
                #if os(macOS)
                Picker("Recording mode", selection: $recorder.translationMode) {
                    Text("Dictate").tag(false)
                    Text("Translate").tag(true)
                }
                .pickerStyle(.segmented)
                .disabled(!idle)
                .onChange(of: recorder.translationMode) {
                    if recorder.translationMode { recorder.reverse = false }
                    resetResult()
                }
                #endif
                if recorder.translationMode {
                    HStack(spacing: 18) {
                        if recorder.reverse { languageMenu } else { Text("English") }
                        if recorder.multilingualURL != nil {
                            Button {
                                recorder.reverse.toggle()
                                prepareForLanguageChange()
                            } label: {
                                Image(systemName: "arrow.left.arrow.right")
                                    .frame(width: 46, height: 42)
                                    .background(ink.opacity(0.10), in: Capsule())
                                    .foregroundStyle(ink)
                            }.accessibilityLabel("Swap translation languages").disabled(!idle)
                        } else { Image(systemName: "arrow.right") }
                        if recorder.reverse { Text("English") } else { languageMenu }
                    }.font(.headline)
                }
            } else if recorder.multilingualURL != nil {
                #if os(macOS)
                Picker("Recording mode", selection: $recorder.translationMode) {
                    Text("Dictate").tag(false)
                    Text("Spanish → English").tag(true)
                }.pickerStyle(.segmented).disabled(!idle)
                    .onAppear { recorder.reverse = true }
                    .onChange(of: recorder.translationMode) { resetResult() }
                #else
                if recorder.translationMode { Text("Spanish → English").font(.headline) }
                #endif
            }
            if let current, idle {
                TranscriptView(note: current, automaticallyStart: current === newTranslation, speaker: speaker)
                    .id(ObjectIdentifier(current))
            } else {
                if recorder.liveEnabled && (active || recorder.phase == .processing) {
                    LiveText(text: recorder.live.text)
                } else { Spacer() }
                VStack(spacing: 12) {
                    if active {
                        Text(String(format: "%02d:%02d", recorder.seconds / 60, recorder.seconds % 60))
                            .font(.system(size: 48, weight: .medium, design: .rounded)).monospacedDigit()
                        Text(recorder.phase == .paused ? "Paused" : "Recording").foregroundStyle(.secondary)
                    } else if idle {
                        Text(recorder.translationMode ? "Speak " + recorder.source.title : "Ready to dictate").font(.largeTitle.bold()).multilineTextAlignment(.center)
                        Text(recorder.translationMode ? "Tap the mic to record. Stop to see both languages." : "Tap the mic to start a new note.")
                            .foregroundStyle(.secondary).multilineTextAlignment(.center)
                    } else {
                        ProgressView()
                        Text(recorder.phase == .requesting ? "Starting microphone…" : recorder.translating ? "Translating to English…" : "Transcribing on device…").font(.headline)
                    }
                }
                Wave(levels: recorder.levels, active: active).frame(height: active ? 55 : 100).padding(.vertical, 12)
                if !active { Spacer() }
            }
            if let error = recorder.error {
                Text(error).font(.callout).foregroundStyle(.red).multilineTextAlignment(.center)
            }
            HStack {
                if active {
                    Button { recorder.cancel() } label: {
                        Image(systemName: "xmark").frame(width: 50, height: 50)
                    }.accessibilityLabel("Discard recording")
                    Spacer()
                }
                Button {
                    speaker.stop()
                    recorder.error = nil
                    if active { recorder.finish() } else { recorder.start() }
                } label: {
                    Image(systemName: active ? "stop.fill" : "mic.fill")
                        .font(.system(size: 32)).foregroundStyle(.white)
                        .frame(width: min(diameter, 96), height: min(diameter, 96))
                        .background(active ? Color.red : ink, in: Circle())
                        .padding(9).background((active ? Color.red : ink).opacity(0.12), in: Circle())
                }.disabled(!idle && !active).accessibilityLabel(active ? "Finish and transcribe" : "Record")
                if active {
                    Spacer()
                    Button { recorder.pauseOrResume() } label: {
                        Image(systemName: recorder.phase == .paused ? "play.fill" : "pause.fill").frame(width: 50, height: 50)
                    }.accessibilityLabel(recorder.phase == .paused ? "Resume" : "Pause")
                }
            }.font(.title2).frame(maxWidth: 320)
            Label(active ? "Up to 5 minutes" : recorder.source != .english ? "On-device · Base multilingual" : "On-device · \(recorder.models.selected.name) English", systemImage: active ? "timer" : "lock.fill")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .buttonStyle(.plain).padding(.horizontal, 24).padding(.vertical, 22)
        .background(LinearGradient(colors: [ink.opacity(0.025), ink.opacity(0.09)], startPoint: .top, endPoint: .bottom))
        #if os(macOS)
        .frame(minWidth: 390, idealWidth: 480, minHeight: 570, idealHeight: 660)
        .sheet(isPresented: $settings) { ModelSettings(recorder: recorder).tint(ink) }
        .sheet(isPresented: $history) { History(current: $current).tint(ink) }
        #endif
    }
    private func prepareForLanguageChange() {
        speaker.stop()
        recorder.error = nil
        newTranslation = nil
    }

    private func resetResult() {
        prepareForLanguageChange()
        current = nil
    }
}

private struct Wave: View {
    let levels: [Double]
    let active: Bool
    var body: some View {
        Canvas { context, size in
            let step = size.width / CGFloat(levels.count)
            for (i, level) in levels.enumerated() {
                let x = Double(i) - 24
                let shape = exp(-x*x/170) * (0.15 + 0.8 * abs(cos(x*0.53))) * (0.75 + 0.25*sin(x*2))
                let height = 4 + (active ? level : shape) * (size.height - 4)
                let rect = CGRect(x: (CGFloat(i)+0.2)*step, y: (size.height-height)/2, width: step*0.6, height: height)
                context.fill(Path(roundedRect: rect, cornerRadius: step/2), with: .color(ink.opacity(active ? 0.95 : 1-abs(x)/32)))
            }
        }.accessibilityHidden(true)
    }
}
