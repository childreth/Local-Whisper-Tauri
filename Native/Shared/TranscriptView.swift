import VoiceKit
import SwiftUI

struct TranscriptView: View {
    let note: Note
    let automaticallyStart: Bool
    let speaker: ReadAloud
    @AppStorage("voice.engine") private var engine = SpeechEngine.apple
    @State private var polished = false
    @State private var showTranslation = true
    @State private var working = false
    @State private var copied = false
    private var text: String {
        if let translated = note.translatedText { return showTranslation ? translated : note.text }
        return polished ? (note.cleaned ?? note.text) : note.text
    }

    var body: some View {
        VStack(spacing: 16) {
            if note.targetLanguage != nil {
                Picker("Transcript language", selection: Binding(get: { showTranslation && note.translatedText != nil }, set: { showTranslation = $0 })) {
                    Text(note.source.nativeName).tag(false)
                    Text(note.target.nativeName).tag(true).disabled(note.translatedText == nil)
                }.pickerStyle(.segmented)
            } else if note.source != .english {
                Text(note.source.nativeName + " · Original").font(.caption).foregroundStyle(.secondary)
            } else if note.cleaned != nil {
                Picker("Version", selection: $polished) {
                    Text("Original").tag(false)
                    Text("Cleaned").tag(true)
                }.pickerStyle(.segmented)
            }
            ScrollView {
                Text(text).font(.title3).lineSpacing(6).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if note.needsTranslation {
                if #available(iOS 18, macOS 15, *) {
                    NoteTranslation(requestedTarget: note.target, note: note, automaticallyStart: automaticallyStart)
                        .id(note.target)
                }
            } else if note.cleaned == nil && note.source == .english && note.translatedText == nil {
                Button {
                    working = true
                    Task {
                        let edited = await Cleanup.polish(note.text)
                        if note.modelContext != nil {
                            note.cleaned = edited
                            polished = true
                        }
                        working = false
                    }
                } label: {
                    Label(working ? "Cleaning up…" : "Clean up", systemImage: "wand.and.stars")
                }.disabled(working)
                Text(Cleanup.supportsRewrite ? "On-device edit · Original preserved" : "Local filler and punctuation rules · Original preserved")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if speaker.speaking, let notice = speaker.notice {
                Text(notice).font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 18) {
                if note.translatedText != nil {
                    Button {
                        speaker.toggle(text, language: (showTranslation ? note.target : note.source).locale)
                    } label: {
                        Image(systemName: speaker.speaking ? "stop.circle.fill" : "speaker.wave.2.fill")
                            .frame(width: 44, height: 44)
                    }.accessibilityLabel(speaker.speaking ? "Stop playback" : "Read aloud")
                }
                Button {
                    #if os(iOS)
                    UIPasteboard.general.string = text
                    #else
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    #endif
                    copied = true
                } label: { Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc") }
                ShareLink(item: text)
            }.font(.headline).foregroundStyle(.indigo).frame(minHeight: 44)
        }
        .onChange(of: text, initial: true) {
            copied = false
            if note.translatedText != nil, (showTranslation ? note.target : note.source) == .english,
               engine == .preset {
                PocketRenderer.shared.prepare(.english, english: engine.englishModel)
            }
        }
        .onChange(of: note.target) { showTranslation = true }
        .onChange(of: showTranslation) { speaker.stop() }
        .onDisappear { speaker.stop() }
    }
}

struct LiveText: View {
    let text: String
    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                Text(text.isEmpty ? "Listening…" : text)
                    .font(.title3).lineSpacing(6)
                    .foregroundStyle(text.isEmpty ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(height: 1).id("end")
            }
            .onChange(of: text) { reader.scrollTo("end", anchor: .bottom) }
        }
    }
}
