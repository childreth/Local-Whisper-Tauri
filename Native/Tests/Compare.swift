import AVFoundation

@main struct Compare {
    static func main() async throws {
        let args = CommandLine.arguments
        let file = try AVAudioFile(forReading: URL(fileURLWithPath: args[1]))
        let buffer = try MicrophoneBuffer(format: file.processingFormat)
        let pcm = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 1024)!
        while file.framePosition < file.length {
            try file.read(into: pcm)
            buffer.append(pcm)
        }
        let samples = try buffer.take()
        let directory = URL(fileURLWithPath: ".build/encoders", isDirectory: true)
        let engine = Whisper(encoders: directory)
        for path in args.dropFirst(2) {
            let url = URL(fileURLWithPath: path)
            guard let model = SpeechModel.allCases.first(where: { $0.filename == url.lastPathComponent }) else { throw DictationError.model }
            try model.validate(url)
            for backend in Backend.choices(for: url, directory: directory) {
                let result = try await engine.benchmark(samples, model: url, backend: backend)
                print(model.name, backend.rawValue, "load", result.load.milliseconds, "median", result.inference.milliseconds, result.text)
            }
        }
        do {
            try SpeechModel.compact.validate(URL(fileURLWithPath: args[1]))
            fatalError("Invalid model accepted")
        } catch {}
    }
}
