// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "VoiceKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "VoiceKit", targets: ["VoiceKit"])],
    dependencies: [
        .package(url: "https://github.com/FluidInference/FluidAudio.git",
                 revision: "07346bf506b60968f88054d58d21e2e0fd66417a", traits: ["TTS"])
    ],
    targets: [.target(name: "VoiceKit", dependencies: ["FluidAudio"]), .testTarget(name: "VoiceKitTests", dependencies: ["VoiceKit", "FluidAudio"])]
)
