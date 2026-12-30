import Foundation
import FluidAudio

public enum VoicePack: String, CaseIterable, Sendable {
    case english = "en", spanish = "es"
    public init?(locale: String) {
        self.init(rawValue: String(locale.prefix(2)).lowercased())
    }
    public var title: String { self == .english ? "English" : "Spanish" }
    public var defaultVoice: String { self == .english ? "alba" : "lola" }
    fileprivate var model: PocketTtsLanguage { self == .english ? .english : .spanish24L }
    fileprivate var folder: URL { Pocket.root.appending(path: model.repoSubdirectory) }
    fileprivate var marker: URL { folder.appending(path: "installed.json") }
    public var presets: [String] {
        guard let data = try? Data(contentsOf: marker) else { return [] }
        return (try? JSONDecoder().decode([String].self, from: data)) ?? []
    }
    public var installed: Bool { !presets.isEmpty }
    public var hasFiles: Bool { FileManager.default.fileExists(atPath: folder.path) }
    fileprivate func manager() -> PocketTtsManager {
        // FluidAudio's info-level messages include the text being spoken.
        AppLogger.minimumLevel = .fault
        AppLogger.mirrorsToConsole = false
        return PocketTtsManager(language: model, directory: folder, precision: .int8)
    }
}

public enum Pocket {
    @TaskLocal static var root = URL.applicationSupportDirectory.appending(path: "LocalWhisperPocket", directoryHint: .isDirectory)
    private static var profile: URL { root.appending(path: "MyVoice.plist") }
    static func prepare() throws {
        var folder = root
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
    }

    public static func install(_ pack: VoicePack, progress: @escaping @Sendable (Double) -> Void) async throws {
        try prepare()
        try FileManager.default.createDirectory(at: pack.folder, withIntermediateDirectories: true)
        let directory = try await PocketTtsResourceDownloader.ensureModels(
            language: pack.model, directory: pack.folder, precision: .int8
        ) { progress($0.fractionCompleted) }
        try Task.checkCancellation()
        let choices = try FileManager.default.contentsOfDirectory(
            at: directory.appending(path: "constants_bin"), includingPropertiesForKeys: nil
        ).filter { $0.pathExtension == "safetensors" }.map { $0.deletingPathExtension().lastPathComponent }.sorted()
        guard choices.contains(pack.defaultVoice) else { throw CocoaError(.fileReadCorruptFile) }
        let manager = pack.manager()
        try await manager.initialize()
        try Task.checkCancellation()
        try JSONEncoder().encode(choices).write(to: pack.marker, options: .atomic)
    }

    public static func remove(_ pack: VoicePack) throws {
        if pack.hasFiles { try FileManager.default.removeItem(at: pack.folder) }
    }

    public static var hasProfile: Bool { FileManager.default.fileExists(atPath: profile.path) }
    public static func deleteProfile() throws {
        if hasProfile { try FileManager.default.removeItem(at: profile) }
    }

    // A single atomic write preserves the old profile if any pack fails.
    private struct Profile: Codable {
        var prompts: [String: Data] = [:]
        func read(_ pack: VoicePack) -> PocketTtsVoiceData? {
            guard let data = prompts[pack.model.repoSubdirectory],
                  !data.isEmpty, data.count % 4096 == 0, data.count <= 125 * 4096 else { return nil }
            var samples = [Float](repeating: 0, count: data.count / 4)
            _ = samples.withUnsafeMutableBytes { data.copyBytes(to: $0) }
            return PocketTtsVoiceData(audioPrompt: samples, promptLength: samples.count / 1024)
        }
    }
    private static func load() throws -> Profile {
        try PropertyListDecoder().decode(Profile.self, from: Data(contentsOf: profile))
    }
    public static var clonedPacks: [VoicePack] {
        guard let keys = try? load().prompts.keys else { return [] }
        return VoicePack.allCases.filter { keys.contains($0.model.repoSubdirectory) }
    }

    public static func clone(samples: [Float]) async throws {
        try prepare()
        let packs = VoicePack.allCases.filter(\.installed)
        guard !packs.isEmpty, samples.count >= 72_000 else { throw CocoaError(.fileReadCorruptFile) }
        var result = Profile()
        for pack in packs {
            try Task.checkCancellation()
            let manager = pack.manager()
            try await manager.initialize()
            let voice = try await manager.cloneVoice(from: samples)
            result.prompts[pack.model.repoSubdirectory] = voice.audioPrompt.withUnsafeBytes { Data($0) }
            guard result.read(pack) != nil else { throw CocoaError(.fileReadCorruptFile) }
        }
        try Task.checkCancellation()
        let data = try PropertyListEncoder().encode(result)
        #if os(iOS)
        try data.write(to: profile, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: profile, options: .atomic)
        #endif
    }

    // Generate off the main actor. Even slow devices can play the finished
    // phrase continuously when inference takes longer than the resulting audio.
    static func synthesize(_ text: String, manager: PocketTtsManager, pack: VoicePack, voice: String?) async throws -> [Float] {
        try Task.checkCancellation()
        try Task.checkCancellation()
        let frames: AsyncThrowingStream<PocketTtsSynthesizer.AudioFrame, Error>
        if let voice {
            frames = try await manager.synthesizeStreaming(text: text, voice: voice)
        } else {
            guard let prompt = try load().read(pack) else { throw CocoaError(.fileNoSuchFile) }
            frames = try await manager.synthesizeStreaming(text: text, voiceData: prompt)
        }
        var samples = [Float]()
        for try await frame in frames {
            try Task.checkCancellation()
            guard !frame.samples.isEmpty, frame.samples.allSatisfy(\.isFinite) else { throw CocoaError(.fileReadCorruptFile) }
            samples.append(contentsOf: frame.samples)
        }
        try Task.checkCancellation()
        guard !samples.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        return samples
    }
}

/// Share one model between previews and translation playback. Only the last
/// short clip is retained, in memory, before speed and pitch are applied.
@MainActor public final class PocketRenderer {
    public static let shared = PocketRenderer()
    private var current: VoicePack?
    private typealias Generate = @Sendable (String, String?) async throws -> [Float]
    private var model: Task<Generate, Error>?
    private var activeModel = EnglishModel.full
    private var expiry: Task<Void, Never>?
    private var generation = 0
    private var clip: (text: String, voice: String?, samples: [Float])?

    public struct Result: Sendable {
        public let samples: [Float]
        public let load: Duration
        public let synthesis: Duration
        public let replay: Bool
    }

    public func clear() {
        generation &+= 1
        expiry?.cancel()
        expiry = nil
        model?.cancel()
        model = nil
        current = nil
        clip = nil
    }

    private func scheduleRelease() {
        expiry?.cancel()
        expiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(60)) } catch { return }
            self?.clear()
        }
    }

    public func prepare(_ pack: VoicePack, english: EnglishModel = .full) {
        let choice = pack == .english ? english : .full
        guard pack == .english ? choice.installed : pack.installed else { return }
        if current != pack || activeModel != choice {
            clear()
            current = pack
            activeModel = choice
            model = Task {
                try Task.checkCancellation()
                if #available(iOS 18, macOS 15, *), let directory = choice.directory, let variant = choice.variant {
                    AppLogger.minimumLevel = .fault
                    AppLogger.mirrorsToConsole = false
                    let manager = PocketTtsSmallManager(model: variant)
                    try await manager.load(from: directory)
                    return { text, voice in
                        guard let voice else { throw CocoaError(.fileReadCorruptFile) }
                        let audio = try await manager.synthesizeSamples(text: text, voice: voice)
                        guard !audio.isEmpty, audio.allSatisfy(\.isFinite) else { throw CocoaError(.fileReadCorruptFile) }
                        return audio
                    }
                }
                let manager = pack.manager()
                try await manager.initialize()
                try Task.checkCancellation()
                return { text, voice in
                    try await Pocket.synthesize(text, manager: manager, pack: pack, voice: voice)
                }
            }
        }
        scheduleRelease()
    }

    public func render(_ text: String, pack: VoicePack, voice: String?, english: EnglishModel = .full, allowReplay: Bool = true) async throws -> Result {
        try Task.checkCancellation()
        let choice = voice == nil ? EnglishModel.full : english
        guard pack == .english ? choice.installed : pack.installed else { throw CocoaError(.fileNoSuchFile) }
        let start = ContinuousClock.now
        prepare(pack, english: choice)
        guard let model else { throw CocoaError(.fileNoSuchFile) }
        if allowReplay, let clip, clip.text == text, clip.voice == voice {
            return Result(samples: clip.samples, load: .zero, synthesis: .zero, replay: true)
        }
        expiry?.cancel()
        let id = generation
        do {
            let generate = try await model.value
            try Task.checkCancellation()
            let ready = ContinuousClock.now
            let samples = try await generate(text, voice)
            try Task.checkCancellation()
            if generation == id {
                clip = samples.count <= 24_000 * 30 ? (text, voice, samples) : nil
                scheduleRelease()
            }
            return Result(samples: samples, load: start.duration(to: ready),
                          synthesis: ready.duration(to: .now), replay: false)
        } catch {
            if generation == id { clear() }
            throw error
        }
    }
}
