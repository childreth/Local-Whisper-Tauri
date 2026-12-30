import AVFoundation

// Fixture from the Spanish restaurant reservation example in README.md.
@main struct Spanish {
    static func main() async throws {
        let args = CommandLine.arguments
        let japanese = args.last == "ja"
        let file = try AVAudioFile(forReading: URL(fileURLWithPath: args[1]))
        let buffer = try MicrophoneBuffer(format: file.processingFormat)
        let pcm = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 1024)!
        while file.framePosition < file.length {
            try file.read(into: pcm)
            buffer.append(pcm)
        }
        let samples = try buffer.take()
        let model = URL(fileURLWithPath: args[2])
        let directory = URL(fileURLWithPath: args[3], isDirectory: true)
        let engine = Whisper(encoders: directory)
        let encoder = Backend.encoder(for: model, directory: directory)
        precondition(encoder?.lastPathComponent == "ggml-base-encoder.mlmodelc")
        for backend in Backend.choices(for: model, directory: directory) {
            let preview = try await LiveTranscript().updating(Array(samples.prefix(32000)), final: false,
                engine: engine, model: model, backend: backend, task: japanese ? .japanese : .spanish)
            let original = try await preview.updating(Array(samples.dropFirst(preview.offset)), final: true,
                engine: engine, model: model, backend: backend, task: japanese ? .japanese : .spanish)
            let english = try await LiveTranscript().updating(samples, final: true,
                engine: engine, model: model, backend: backend, task: japanese ? .japaneseToEnglish : .spanishToEnglish)
            print(backend.rawValue, original.text, english.text)
            guard original.text.localizedCaseInsensitiveContains(japanese ? "東京" : "mesa"),
                  english.text.localizedCaseInsensitiveContains(japanese ? "Tokyo" : "table") else { throw DictationError.inference }
        }
    }
}
