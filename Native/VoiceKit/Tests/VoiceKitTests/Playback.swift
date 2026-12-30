import FluidAudio
import Testing
import Foundation
@testable import VoiceKit

@Test func fallback() async throws {
    #expect(VoicePack(locale: "ja-JP") == nil)
    #expect(VoicePack(locale: "es-MX") == .spanish)
    #expect(VoicePack(locale: "en-US") == .english)
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try await Pocket.$root.withValue(root) {
        #expect(!VoicePack.english.installed)
        #expect(!Pocket.hasProfile)
        try await #require(throws: CocoaError.self) {
            _ = try await PocketRenderer.shared.render("Test", pack: .english, voice: "alba")
        }
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["POCKET_SMOKE"] == "1"))
@MainActor func synthesis() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "LW-VoiceKit-Smoke")
    try await Pocket.$root.withValue(root) {
        for pack in VoicePack.allCases {
            try await Pocket.install(pack) { _ in }
            let sentence = pack == .english ? "Hello, how are you today?" : "Hola, ¿cómo estás hoy?"
            let first = try await PocketRenderer.shared.render(sentence, pack: pack, voice: pack.defaultVoice)
            let samples = first.samples
            let second = try await PocketRenderer.shared.render(sentence + "!", pack: pack, voice: pack.defaultVoice)
            let start = ContinuousClock.now
            let repeatClip = try await PocketRenderer.shared.render(sentence + "!", pack: pack, voice: pack.defaultVoice)
            print(pack.title, "load", first.load, "generate", first.synthesis, "warm load", second.load, "warm generate", second.synthesis, "replay", start.duration(to: .now))
            #expect(!first.replay && !second.replay && repeatClip.replay)
            #expect(repeatClip.samples == second.samples)
            #expect(samples.count > 6000)
            #expect(samples.contains { abs($0) > 0.01 })
        }
        PocketRenderer.shared.clear()
        if #available(macOS 15, iOS 18, *) {
            for choice in [EnglishModel.small, .medium] {
                try await choice.install { _ in }
                #expect(choice.installed && choice.presets.contains("alba"))
                let result = try await PocketRenderer.shared.render("Good morning!", pack: .english, voice: "alba", english: choice)
                #expect(!result.replay && result.samples.count > 6000)
                let newAudio = try await PocketRenderer.shared.render("Good morning!", pack: .english, voice: "alba", english: choice, allowReplay: false)
                #expect(!newAudio.replay)
            }
            PocketRenderer.shared.clear()
        }
        // Exercise serialization with a synthetic tone, never a person's recording.
        let tone = (0..<96000).map { Float(sin(Double($0) * 0.06)) * 0.15 }
        try await Pocket.clone(samples: tone)
        #expect(Pocket.clonedPacks.count == 2)
        ModelHub.offlineMode = true
        defer { ModelHub.offlineMode = false }
        for pack in VoicePack.allCases {
            let samples = try await PocketRenderer.shared.render(pack == .english ? "Good morning!" : "¡Buenos días!", pack: pack, voice: nil).samples
            #expect(!samples.isEmpty)
        }
        PocketRenderer.shared.clear()
        try Pocket.deleteProfile()
        #expect(!Pocket.hasProfile)
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["POCKET_FAST"] == "1"))
func smallModels() async throws {
    guard #available(macOS 15, iOS 18, *) else { return }
    let root = FileManager.default.temporaryDirectory.appending(path: "LW-VoiceKit-Smoke")
    for model in [PocketTtsSmallModel.english7m, .english18m] {
        let manager = PocketTtsSmallManager(model: model)
        try await manager.initialize(directory: root)
        for text in ["Hello, how are you today?", "We can take the train into town tomorrow morning, and then walk through the park to meet our friends for lunch."] {
            let start = ContinuousClock.now
            let samples = try await manager.synthesizeSamples(text: text, voice: "alba", seed: 42)
            print("BENCH", model.rawValue, samples.count / 24, "ms audio", start.duration(to: .now))
            #expect(samples.count > 6000 && samples.allSatisfy(\.isFinite))
            #expect(samples.contains { abs($0) > 0.01 })
        }
    }
}

@Test func removeOnlySelectedDownload() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    try Pocket.$root.withValue(root) {
        for choice in [EnglishModel.small, .medium] {
            let folder = try #require(choice.directory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            #expect(choice.hasFiles && !choice.installed)
            try Data("[]".utf8).write(to: folder.appending(path: "installed.json"))
        }
        #expect(EnglishModel.playbackModels == [.small, .medium])
        #expect(EnglishModel.playbackSelection("100M") == .small)
        #expect(EnglishModel.playbackSelection("2M") == .small)
        #expect(EnglishModel.playbackSelection("18M") == .medium)
        try EnglishModel.small.remove()
        #expect(EnglishModel.playbackSelection("7M") == .medium)
        #expect(!EnglishModel.small.hasFiles)
        #expect(EnglishModel.medium.hasFiles)
    }
}
