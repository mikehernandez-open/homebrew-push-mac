// swift-tools-version: 6.0
import PackageDescription

// PushCore has no Apple frameworks, so its tests also run on Linux.
var targets: [Target] = [
    .target(name: "PushCore"),
    .testTarget(name: "PushCoreTests", dependencies: ["PushCore"]),
]
var products: [Product] = [
    .library(name: "PushCore", targets: ["PushCore"])
]

#if os(macOS)
targets += [
    .target(name: "PushAudio", dependencies: ["PushCore"]),
    .executableTarget(name: "PushMac", dependencies: ["PushCore", "PushAudio"]),
    .executableTarget(name: "push-audio-check", dependencies: ["PushAudio"]),
]
products += [
    .executable(name: "PushMac", targets: ["PushMac"]),
    .executable(name: "push-audio-check", targets: ["push-audio-check"]),
]
#endif

let package = Package(
    name: "PushMac",
    platforms: [.macOS(.v15)],
    products: products,
    targets: targets,
    swiftLanguageModes: [.v5]
)
