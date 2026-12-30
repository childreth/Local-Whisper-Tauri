import Foundation
import CryptoKit
import Observation

enum SpeechModel: String, CaseIterable, Identifiable {
    case base = "base.en"
    case tiny = "tiny.en"
    case compact = "small.en-q5_1"
    case small = "small.en"

    var id: String { rawValue }
    var name: String {
        switch self {
        case .base: "Base"
        case .tiny: "Tiny"
        case .compact: "Small Q5"
        case .small: "Small"
        }
    }
    var bytes: Int64 {
        switch self {
        case .base: 147964211
        case .tiny: 77704715
        case .compact: 190098681
        case .small: 487614201
        }
    }
    var digest: String {
        switch self {
        case .base: "a03779c86df3323075f5e796cb2ce5029f00ec8869eee3fdfb897afe36c6d002"
        case .tiny: "921e4cf8686fdd993dcd081a5da5b6c365bfde1162e72b08d75ac75289920b1f"
        case .compact: "bfdff4894dcb76bbf647d56263ea2a96645423f1669176f4844a1bf8e478ad30"
        case .small: "c6138d6d58ecc8322097e0f987c32f1be8bb0a18532a3f88f734d1bbf9c41e5d"
        }
    }
    var filename: String { "ggml-\(rawValue).bin" }
    var url: URL {
        if self == .base { return Bundle.main.url(forResource: "base", withExtension: "bin") ?? Bundle.main.bundleURL.appendingPathComponent("base.bin") }
        return URL.applicationSupportDirectory.appending(path: "LocalWhisper/Models/\(filename)")
    }
    var installed: Bool {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) == Int(bytes)
    }

    func validate(_ file: URL) throws {
        guard try file.resourceValues(forKeys: [.fileSizeKey]).fileSize == Int(bytes) else {
            throw ModelError.invalid
        }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = SHA256()
        while let data = try handle.read(upToCount: 1024 * 1024), !data.isEmpty {
            try Task.checkCancellation()
            hash.update(data: data)
        }
        guard hash.finalize().map({ String(format: "%02x", $0) }).joined() == digest else {
            throw ModelError.invalid
        }
    }

    func download(to destination: URL? = nil, progress: @escaping @Sendable (Double) -> Void) async throws {
        guard self != .base else { throw ModelError.invalid }
        let url = destination ?? self.url
        let source = URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/\(filename)")!
        let delegate = DownloadProgress(expected: bytes, report: progress)
        let (tmp, response) = try await URLSession.shared.download(from: source, delegate: delegate)
        defer { try? FileManager.default.removeItem(at: tmp) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw ModelError.server }
        progress(1)
        try validate(tmp)
        var folder = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var options = URLResourceValues()
        options.isExcludedFromBackup = true
        try folder.setResourceValues(options)
        try Task.checkCancellation()
        if FileManager.default.fileExists(atPath: url.path) {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp)
        } else {
            try FileManager.default.moveItem(at: tmp, to: url)
        }
    }
}

private enum ModelError: LocalizedError {
    case server, invalid
    var errorDescription: String? {
        switch self {
        case .server: "The model server could not complete the download. Try again later."
        case .invalid: "The model file failed verification. Please download it again."
        }
    }
}

private final class DownloadProgress: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    let expected: Int64
    let report: @Sendable (Double) -> Void
    init(expected: Int64, report: @escaping @Sendable (Double) -> Void) {
        self.expected = expected
        self.report = report
    }
    private var observation: NSKeyValueObservation?
    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        observation = task.observe(\.countOfBytesReceived, options: [.old, .new]) { [expected, report] _, change in
            let total = change.newValue ?? 0
            if total / 1_000_000 != (change.oldValue ?? 0) / 1_000_000 {
                report(min(1, Double(total) / Double(expected)))
            }
        }
    }
}

@MainActor @Observable final class ModelLibrary {
    private(set) var installed = SpeechModel.allCases.filter(\.installed)
    private(set) var selected: SpeechModel = .base
    private(set) var downloading: SpeechModel?
    private(set) var progress = 0.0
    private var task: Task<Void, Never>?
    var error: String?

    init() {
        if let saved = UserDefaults.standard.string(forKey: "speechModel"),
           let model = SpeechModel(rawValue: saved), installed.contains(model) {
            selected = model
        }
    }

    func select(_ model: SpeechModel) {
        guard installed.contains(model) else { return }
        selected = model
        UserDefaults.standard.set(model.rawValue, forKey: "speechModel")
    }

    func remove(_ model: SpeechModel) {
        guard model != .base, model != selected else { return }
        do {
            try FileManager.default.removeItem(at: model.url)
            installed.removeAll { $0 == model }
        } catch { self.error = error.localizedDescription }
    }

    func cancel() { task?.cancel() }

    func download(_ model: SpeechModel) {
        guard downloading == nil, !installed.contains(model), model != .base else { return }
        error = nil
        downloading = model
        progress = 0
        task = Task {
            defer {
                installed = SpeechModel.allCases.filter(\.installed)
                downloading = nil
                task = nil
            }
            do {
                try await model.download { fraction in
                    Task { @MainActor in
                        if self.downloading == model { self.progress = max(self.progress, fraction) }
                    }
                }
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }
}
