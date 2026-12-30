import Foundation
import SwiftData
import Translation

// Run against an isolated store with Apple's English and Spanish packs installed.
@main struct EnglishSpanishTest {
    static func main() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let config = ModelConfiguration(url: directory.appending(path: "test.store"), cloudKitDatabase: .none)
        let original = "Hello, I would like a table for two people tomorrow at eight in the evening."
        do {
            let container = try ModelContainer(for: Note.self, configurations: config)
            let context = ModelContext(container)
            let note = Note(original, target: .spanish)
            context.insert(note)
            context.insert(Note("Hola", source: .spanish, target: .english, translation: "Hello"))
            context.insert(Note("Ordinary dictation"))
            let japanese = Note("Good morning", target: .japanese)
            context.insert(japanese)
            let reverse = Note("こんにちは", source: .japanese, target: .english)
            context.insert(reverse)
            try reverse.saveTranslation("Hello")
            try context.save()
            japanese.targetLanguage = "es"
            try japanese.saveTranslation("Buenos días")
            japanese.targetLanguage = "ja"
            precondition(japanese.needsTranslation && japanese.translatedText == nil)
            try japanese.saveTranslation("おはようございます")
            japanese.targetLanguage = "es"
            precondition(japanese.translatedText == "Buenos días")
            japanese.targetLanguage = "ja"
            try context.save()
            try context.save()
            do {
                try note.saveTranslation("  ")
                fatalError("An empty response was accepted")
            } catch { precondition(note.needsTranslation && note.text == original) }
        }
        do {
            let container = try ModelContainer(for: Note.self, configurations: config)
            let notes = try ModelContext(container).fetch(FetchDescriptor<Note>())
            precondition(notes.contains { $0.target == .japanese && $0.translatedText == "おはようございます" && !$0.needsTranslation })
            precondition(notes.contains { $0.source == .japanese && $0.target == .english && $0.translatedText == "Hello" })
            print("Japanese history in both directions passed.")
        }
        let source = Locale.Language(identifier: "en")
        let japanese = Locale.Language(identifier: "ja")
        if await LanguageAvailability().status(from: source, to: japanese) == .installed {
            let forward = TranslationSession(installedSource: source, target: japanese)
            let reverse = TranslationSession(installedSource: japanese, target: source)
            print(try await forward.translate("Tomorrow I will meet a friend in Tokyo.").targetText)
            print(try await reverse.translate("明日は東京駅で友達と会います。").targetText)
        } else { print("Japanese Apple Translation pack unavailable on this Mac.") }
        let target = Locale.Language(identifier: "es")
        guard await LanguageAvailability().status(from: source, to: target) == .installed else {
            print("Install English and Spanish on this Mac to run the translation check.")
            return
        }
        do {
            let container = try ModelContainer(for: Note.self, configurations: config)
            let context = ModelContext(container)
            let notes = try context.fetch(FetchDescriptor<Note>())
            let pending = notes.filter(\.needsTranslation)
            precondition(pending.count == 1)
            let session = TranslationSession(installedSource: source, target: target)
            let response = try await session.translate(pending[0].text)
            try pending[0].saveTranslation(response.targetText)
            print(response.targetText)
        }
        let container = try ModelContainer(for: Note.self, configurations: config)
        let context = ModelContext(container)
        let notes = try context.fetch(FetchDescriptor<Note>())
        precondition(notes.count == 5 && !notes.contains(where: \.needsTranslation))
        precondition(notes.contains { $0.text == original && $0.translatedText?.localizedCaseInsensitiveContains("mesa") == true })
        precondition(notes.contains { $0.text == "Hola" && $0.translatedText == "Hello" })
        print("Original, retry, translation and reopened note checks passed.")
    }
}
