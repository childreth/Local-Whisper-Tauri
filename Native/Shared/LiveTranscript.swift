import Accelerate
import Foundation

// Indexes are relative to the first uncommitted sample. Use 20 ms windows,
// retaining 240 ms on both sides of speech to protect quiet consonants.
struct SpeechWindow {
    static let frame = 320
    static let padding = 12 * frame
    let range: Range<Int>
    let advance: Int
    let overlapsNext: Bool

    init?(_ samples: [Float], final: Bool) {
        let frame = Self.frame
        let end = min(samples.count, 24 * MicrophoneBuffer.rate)
        var first: Int?
        var last = 0
        var split = 0
        for i in stride(from: 0, to: end, by: frame) {
            let block = samples[i..<min(i + frame, end)]
            if vDSP.rootMeanSquare(block) >= 0.001 {
                if first == nil { first = i }
                last = block.endIndex
            } else if last > 0, last >= 16000, i - last >= 28 * frame {
                split = last + Self.padding
                break
            }
        }
        guard let first else { return nil }
        let long = split == 0 && samples.count > end
        let start = max(0, first - Self.padding)
        let stop = split > 0 ? split : min(end, last + Self.padding)
        range = start..<stop
        overlapsNext = long
        if long {
            advance = end - MicrophoneBuffer.rate
        } else if split > 0 || final {
            advance = split > 0 ? split : samples.count
        } else {
            advance = 0
        }
    }
}

struct LiveTranscript {
    private(set) var offset = 0
    private var committed = ""
    private var partial = ""
    private var lastRange: Range<Int>?
    private var overlap = false
    private var japanese = false
    var text: String {
        guard japanese else { return Self.join(committed, partial, overlap: overlap) }
        if overlap {
            for count in stride(from: min(24, committed.count, partial.count), through: 2, by: -1) {
                if committed.suffix(count) == partial.prefix(count) { return committed + partial.dropFirst(count) }
            }
        }
        return committed + partial
    }

    static func join(_ prefix: String, _ suffix: String, overlap: Bool) -> String {
        if prefix.isEmpty { return suffix }
        if suffix.isEmpty { return prefix }
        if !overlap { return prefix + " " + suffix }
        let a = prefix.split(separator: " ")
        let b = suffix.split(separator: " ")
        func key(_ token: Substring) -> String {
            token.lowercased().trimmingCharacters(in: .punctuationCharacters)
        }
        for n in stride(from: min(10, a.count, b.count), through: 1, by: -1) {
            if a.suffix(n).map(key) == b.prefix(n).map(key) {
                return ([prefix] + b.dropFirst(n).map(String.init)).joined(separator: " ")
            }
        }
        return prefix + " " + suffix
    }

    // Only one preview runs at a time. A final pass catches up from the last
    // committed pause, even if Stop arrived during a slow inference.
    func updating(_ tail: [Float], final: Bool, engine: Whisper, model: URL, backend: Backend, task: SpeechTask = .english) async throws -> Self {
        var next = self
        next.japanese = task == .japanese
        let base = offset
        repeat {
            try Task.checkCancellation()
            let cursor = next.offset - base
            let remaining = cursor == 0 ? tail : Array(tail.dropFirst(cursor))
            guard remaining.count >= 4800 else {
                if final && next.text.isEmpty { throw DictationError.audio }
                break
            }
            guard let window = SpeechWindow(remaining, final: final) else {
                // Advance over pure silence, keeping enough pre-roll for the next word.
                if remaining.count > 24 * MicrophoneBuffer.rate {
                    next.offset += 23 * MicrophoneBuffer.rate
                    continue
                }
                break
            }
            if !final && window.advance == 0 && window.range.count < 16000 { break }
            if next.lastRange != window.range {
                let cut = window.range.count >= 4800 ? Array(remaining[window.range]) : remaining
                next.partial = try await engine.transcribe(cut, model: model, backend: backend, task: task)
                next.lastRange = window.range
            }
            guard window.advance > 0 else { break }
            next.committed = next.text
            next.partial = ""
            next.overlap = window.overlapsNext
            next.offset += window.advance
            next.lastRange = nil
        } while final && next.offset - base < tail.count
        if final && next.text.isEmpty {
            if !tail.contains(where: { abs($0) > 0.00001 }) { throw DictationError.noInput }
            throw DictationError.silence
        }
        return next
    }
}
