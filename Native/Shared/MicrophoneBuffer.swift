import AVFoundation
import Accelerate

// The tap runs on an audio thread. Only publish samples the converter actually
// delivered, so the meter, timer and Whisper all see the same recording.
final class MicrophoneBuffer {
    static let rate = 16_000
    static let limit = rate * 300
    private let lock = NSLock()
    private let converter: AVAudioConverter
    private var output: AVAudioPCMBuffer?
    private var samples = [Float]()
    private var level = 0.0
    private var failure: DictationError?
    private var accepting = true

    init(format: AVAudioFormat, rate: Int = MicrophoneBuffer.rate) throws {
        guard format.sampleRate > 0, format.channelCount > 0,
              let target = AVAudioFormat(standardFormatWithSampleRate: Double(rate), channels: 1),
              let converter = AVAudioConverter(from: format, to: target)
        else { throw DictationError.format }
        self.converter = converter
        samples.reserveCapacity(Self.rate * 30)
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        defer { lock.unlock() }
        guard accepting, failure == nil, samples.count < Self.limit, buffer.frameLength > 0 else { return }
        guard buffer.format == converter.inputFormat else { failure = .format; return }
        let capacity = AVAudioFrameCount(ceil(Double(buffer.frameLength) * converter.outputFormat.sampleRate / buffer.format.sampleRate)) + 256
        if output == nil || output!.frameCapacity < capacity {
            output = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: capacity)
        }
        guard let output else { failure = .format; return }
        output.frameLength = 0
        var supplied = false
        var error: NSError?
        let result = converter.convert(to: output, error: &error) { _, status in
            if supplied {
                status.pointee = .noDataNow
                return nil
            }
            supplied = true
            status.pointee = .haveData
            return buffer
        }
        guard result != .error, let data = output.floatChannelData?[0] else {
            failure = .format
            return
        }
        let count = min(Int(output.frameLength), Self.limit - samples.count)
        guard count > 0 else { return }
        let frames = UnsafeBufferPointer(start: data, count: count)
        samples.append(contentsOf: frames)
        level = min(1, sqrt(Double(vDSP.rootMeanSquare(frames))) * 3)
    }

    func status() -> (count: Int, level: Double, error: DictationError?) {
        lock.lock()
        defer { lock.unlock() }
        return (samples.count, level, failure)
    }

    func snapshot(from offset: Int) -> [Float] {
        lock.lock()
        defer { lock.unlock() }
        // Copy only the open phrase. Never share the tap's growing array.
        return Array(samples.dropFirst(offset).prefix(25 * Self.rate))
    }

    func take() throws -> [Float] {
        lock.lock()
        defer { lock.unlock() }
        accepting = false
        if let failure { throw failure }
        guard !samples.isEmpty else { throw DictationError.noInput }
        let result = samples
        samples = []
        return result
    }
}
