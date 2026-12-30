import Foundation

@main struct DownloadTest {
    static func main() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = SpeechModel.tiny
        let file = folder.appending(path: model.filename)
        try await model.download(to: file) { progress in
            print("download", Int(progress * 100))
        }
        try model.validate(file)
        print("Verified Tiny English download")
    }
}
