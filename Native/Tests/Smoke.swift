import AVFoundation

@main struct Smoke {
    // Feed the same converter used by the input tap in microphone-sized chunks.
    static func capture(_ path: String) throws -> [Float] {
        let file = try AVAudioFile(forReading: URL(fileURLWithPath: path))
        let format = file.processingFormat
        let input = try MicrophoneBuffer(format: format)
        let voice = try MicrophoneBuffer(format: format, rate: 24_000)
        let audio = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024)!
        do {
            _ = try MicrophoneBuffer(format: format).take()
            fatalError("Missing audio was accepted")
        } catch DictationError.noInput {}
        var peak = 0.0
        while file.framePosition < file.length {
            try file.read(into: audio, frameCount: 1024)
            guard audio.frameLength > 0 else { break }
            input.append(audio)
            voice.append(audio)
            peak = max(peak, input.status().level)
        }
        let samples = try input.take()
        let voiceSamples = try voice.take()
        precondition(abs(Double(voiceSamples.count) - Double(file.length) * 24000 / format.sampleRate) < 128)
        let expected = Double(file.length) * 16000 / format.sampleRate
        print(format, samples.count, "frames, peak", peak)
        precondition(abs(Double(samples.count) - expected) < 128 && peak > 0)
        return samples
    }

    static func main() async throws {
        let args = CommandLine.arguments
        let engine = Whisper()
        let model = URL(fileURLWithPath: args[1])
        do {
            _ = try await engine.transcribe(Array(repeating: 0, count: 16000), model: model)
            fatalError("Zero signal was accepted")
        } catch DictationError.noInput {}
        var outputs = [String]()
        for path in [args[2], args[3], args[2]] {
            let result = try await engine.transcribe(capture(path), model: model)
            outputs.append(result)
        }
        precondition(outputs[0] == outputs[2] && outputs[0] != outputs[1])
        print(outputs)
        let a = try capture(args[2])
        let b = try capture(args[3])
        let silence = [Float](repeating: 0, count: 16000)
        precondition(SpeechWindow(silence, final: true) == nil)
        let first = silence + a + silence
        let window = SpeechWindow(first, final: false)!
        precondition(window.range.lowerBound > 0 && window.range.upperBound < first.count)
        precondition(LiveTranscript.join("Open the blue", "the blue notebook", overlap: true) == "Open the blue notebook")
        precondition(LiveTranscript.join("Yes.", "Yes.", overlap: false) == "Yes. Yes.")
        let pending = Task {
            try await LiveTranscript().updating(Array(a.prefix(24000)), final: false, engine: engine, model: model, backend: .cpu)
        }
        // Stop while a partial is outstanding, then finalize exactly once.
        let inFlight = try await pending.value
        let stopped = try await inFlight.updating(Array(a.dropFirst(inFlight.offset)), final: true, engine: engine, model: model, backend: .cpu)
        let fromScratch = try await LiveTranscript().updating(a, final: true, engine: engine, model: model, backend: .cpu)
        precondition(stopped.text == fromScratch.text)
        let preview = try await LiveTranscript().updating(first, final: false, engine: engine, model: model, backend: .cpu)
        precondition(preview.offset > 0 && !preview.text.isEmpty)
        let joined = first + b + silence
        let result = try await preview.updating(Array(joined.dropFirst(preview.offset)), final: true, engine: engine, model: model, backend: .cpu)
        let complete = try await LiveTranscript().updating(joined, final: true, engine: engine, model: model, backend: .cpu)
        print("Preview:", preview.text, "Final:", result.text)
        precondition(result.text == complete.text && result.text.hasPrefix(preview.text) && result.text != preview.text)
        let repeatEnd = try await preview.updating(Array(first.dropFirst(preview.offset)), final: true, engine: engine, model: model, backend: .cpu)
        precondition(repeatEnd.text == preview.text)
        precondition(Cleanup.basic("Um, I I meant Thursday, actually no Friday") == "I meant Friday.")
        precondition(Cleanup.basic("I did not order 15 copies.") == "I did not order 15 copies.")
        print("Live transcript, silence, overlap and cleanup checks passed")
    }
}
