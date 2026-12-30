import Foundation
import SwiftData

enum SpeechLanguage: String, CaseIterable {
    case english = "en", spanish = "es", japanese = "ja", portuguese = "pt"

    var title: String {
        switch self { case .english: "English"; case .spanish: "Spanish"; case .portuguese: "Portuguese"; case .japanese: "Japanese" }
    }
    var nativeName: String {
        switch self { case .english: "English"; case .spanish: "Español"; case .portuguese: "Português"; case .japanese: "日本語" }
    }
    var locale: String {
        switch self { case .english: "en-US"; case .spanish: "es-MX"; case .portuguese: "pt-BR"; case .japanese: "ja-JP" }
    }
}

@Model final class Note {
    var date: Date
    var text: String
    var cleaned: String?
    var sourceLanguage: String?
    var englishTranslation: String?
    var spanishTranslation: String?
    var portugueseTranslation: String?
    var japaneseTranslation: String?
    var targetLanguage: String?

    var source: SpeechLanguage { SpeechLanguage(rawValue: sourceLanguage ?? "") ?? .english }
    var target: SpeechLanguage { SpeechLanguage(rawValue: targetLanguage ?? "") ?? (source == .english ? .spanish : .english) }
    var translatedText: String? {
        switch target {
        case .english: englishTranslation
        case .spanish: spanishTranslation
        case .japanese: japaneseTranslation
        case .portuguese: portugueseTranslation
        }
    }
    var needsTranslation: Bool { targetLanguage != nil && source != target && translatedText == nil }

    func saveTranslation(_ text: String) throws {
        guard let context = modelContext, !isDeleted, needsTranslation else { return }
        let result = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.isEmpty else { throw TranslationIssue.empty }
        switch target {
        case .english: englishTranslation = result
        case .spanish: spanishTranslation = result
        case .portuguese: portugueseTranslation = result
        case .japanese: japaneseTranslation = result
        }
        do { try context.save() }
        catch {
            switch target {
            case .english: englishTranslation = nil
            case .portuguese: portugueseTranslation = nil
            case .japanese: japaneseTranslation = nil
            case .spanish: spanishTranslation = nil
            }
            throw error
        }
    }

    init(_ text: String, source: SpeechLanguage = .english, target: SpeechLanguage? = nil, translation: String? = nil) {
        targetLanguage = target?.rawValue
        sourceLanguage = source.rawValue
        englishTranslation = translation
        self.text = text
        date = .now
    }
}

private enum TranslationIssue: LocalizedError {
    case empty
    var errorDescription: String? { "No translation was returned. Please try again." }
}
