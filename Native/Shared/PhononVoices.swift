#if canImport(MLXAudioTTS)
import SwiftUI

struct PhononVoice: Decodable, Identifiable {
    let voice_id: String
    let name: String
    let language: String
    let locale: String
    let gender: String?

    var id: String { voice_id }
    static func key(_ language: SpeechLanguage) -> String { "voice.phonon." + language.rawValue }
    private static let folder = (Bundle.main.resourceURL ?? Bundle.main.bundleURL).appending(path: "MLXModels/catalog")
    var file: URL { Self.folder.appending(path: id + ".safetensors") }

    static let catalog: [PhononVoice] = {
        guard let data = try? Data(contentsOf: folder.appending(path: "voices.json")),
              let voices = try? JSONDecoder().decode([Self].self, from: data) else { return [] }
        return voices.filter { FileManager.default.fileExists(atPath: $0.file.path) }
    }()

    static func find(_ id: String, for language: SpeechLanguage) -> Self? {
        catalog.first { $0.language == language.rawValue && $0.id == id }
    }

    var group: String {
        let region: String
        switch locale {
        case "en-us": region = "United States"
        case "en-gb": region = "United Kingdom"
        case "es-es": region = "Spain"
        case "es-mx": region = "Mexico"
        case "pt-br": region = "Brazil"
        case "ja-jp": region = "Japan"
        case "characters": return "Character voices"
        default: region = locale
        }
        return [region, gender?.capitalized].compactMap { $0 }.joined(separator: " · ")
    }
}

struct PhononVoiceLink: View {
    let language: SpeechLanguage
    @AppStorage private var selection: String

    init(language: SpeechLanguage) {
        self.language = language
        _selection = AppStorage(wrappedValue: "", PhononVoice.key(language))
    }

    var body: some View {
        if Phonon.directory(language) == nil {
            LabeledContent(language.title, value: "Apple fallback")
        } else if PhononVoice.catalog.contains(where: { $0.language == language.rawValue }) {
            NavigationLink {
                PhononVoiceList(language: language, selection: $selection)
            } label: {
                VStack(alignment: .leading) {
                    Text(language.title)
                    Text("\(PhononVoice.catalog.filter { $0.language == language.rawValue }.count) voices · " + (PhononVoice.find(selection, for: language)?.name ?? "Default voice"))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        } else {
            LabeledContent(language.title, value: "Default voice")
        }
    }
}

private struct PhononVoiceList: View {
    let language: SpeechLanguage
    @AppStorage("voice.engine") private var engine = SpeechEngine.apple
    @Binding var selection: String
    @State private var preview = ReadAloud()
    @State private var audition: String?
    @Environment(\.scenePhase) private var phase

    var body: some View {
        let groups = Dictionary(grouping: PhononVoice.catalog.filter { $0.language == language.rawValue }, by: \.group)
        List {
            Section {
                row("Default voice", id: "")
            } footer: {
                Text("Tap Play to preview. Tap a name to use Phonon with that voice.")
            }
            ForEach(groups.keys.sorted { a, b in
                if a == "Character voices" { return false }
                if b == "Character voices" { return true }
                return a < b
            }, id: \.self) { group in
                Section(group) {
                    ForEach(groups[group] ?? []) { voice in
                        row(voice.name, id: voice.id)
                    }
                }
            }
        }
        .navigationTitle(language.title + " voices")
        .onDisappear { preview.stop() }
        .onChange(of: phase) { if phase != .active { preview.stop() } }
    }

    private func row(_ name: String, id: String) -> some View {
        let selected = (PhononVoice.find(selection, for: language)?.id ?? "") == id
        let playing = audition == id && preview.speaking
        return VStack(alignment: .leading) {
            HStack {
                Button {
                    if audition != id { preview.stop(); audition = nil }
                    selection = id
                    engine = .phonon
                } label: {
                    HStack {
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selected ? Color.accentColor : .secondary)
                        Text(name).foregroundStyle(.primary)
                        Spacer()
                    }.frame(minHeight: 44).contentShape(Rectangle())
                }.accessibilityAddTraits(selected ? .isSelected : [])
                Button {
                    preview.stop()
                    audition = playing ? nil : id
                    if !playing {
                        preview.toggle(Phonon.sample(language), language: language.locale, phononVoice: id)
                    }
                } label: {
                    Image(systemName: playing ? "stop.circle.fill" : "play.circle")
                        .font(.title2).frame(width: 44, height: 44)
                }.accessibilityLabel((playing ? "Stop " : "Preview ") + name)
            }.buttonStyle(.borderless)
            if audition == id, let notice = preview.notice {
                Text(notice).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
#endif
