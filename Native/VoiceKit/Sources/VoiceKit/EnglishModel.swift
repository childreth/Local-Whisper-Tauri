import Foundation
import FluidAudio

public enum EnglishModel: String, CaseIterable, Sendable {
    case small = "7M", medium = "18M", full = "100M"

    public static let playbackModels: [Self] = [.small, .medium]

    public static func playbackSelection(_ raw: String?) -> Self {
        let installed = playbackModels.filter(\.installed)
        return installed.first { $0.rawValue == raw } ?? installed.first ?? .small
    }

    public var size: String {
        switch self {
        case .small: "57 MB"
        case .medium: "167 MB"
        case .full: "470 MB"
        }
    }

    var variant: PocketTtsSmallModel? {
        switch self {
        case .small: .english7m
        case .medium: .english18m
        case .full: nil
        }
    }

    public var supported: Bool {
        if self == .full { return true }
        guard #available(iOS 18, macOS 15, *) else { return false }
        return true
    }

    var directory: URL? {
        guard let variant else { return nil }
        return Pocket.root.appending(path: "Models/pocket-tts").appending(path: variant.repoSubdirectory)
    }

    public var hasFiles: Bool {
        if self == .full { return VoicePack.english.hasFiles }
        guard let directory else { return false }
        return FileManager.default.fileExists(atPath: directory.path)
    }

    public var installed: Bool {
        if self == .full { return VoicePack.english.installed }
        guard supported, let directory else { return false }
        return FileManager.default.fileExists(atPath: directory.appending(path: "installed.json").path)
    }

    public var presets: [String] {
        if self == .full { return VoicePack.english.presets }
        guard let directory, installed,
              let files = try? FileManager.default.contentsOfDirectory(at: directory.appending(path: "constants_bin"), includingPropertiesForKeys: nil)
        else { return [] }
        return files.filter { $0.pathExtension == "safetensors" }.map { $0.deletingPathExtension().lastPathComponent }.sorted()
    }

    public func install(progress: @escaping @Sendable (Double) -> Void) async throws {
        if self == .full { return try await Pocket.install(.english, progress: progress) }
        guard #available(iOS 18, macOS 15, *), let variant, let directory else {
            throw CocoaError(.featureUnsupported)
        }
        try Pocket.prepare()
        let folder = try await PocketTtsSmallDownloader.ensurePack(variant, directory: Pocket.root) {
            progress($0.fractionCompleted)
        }
        try Task.checkCancellation()
        let manager = PocketTtsSmallManager(model: variant)
        try await manager.load(from: folder)
        let names = try await manager.availableVoices()
        guard names.contains("alba") else { throw CocoaError(.fileReadCorruptFile) }
        try Task.checkCancellation()
        try JSONEncoder().encode(names).write(to: directory.appending(path: "installed.json"), options: .atomic)
    }

    public func remove() throws {
        if self == .full { return try Pocket.remove(.english) }
        guard let directory, hasFiles else { return }
        try FileManager.default.removeItem(at: directory)
    }
}
