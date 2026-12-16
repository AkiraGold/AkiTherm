// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "AkiMacCheck",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(name: "AkiMacCheck", path: "Sources/AkiMacCheck")
    ],
    swiftLanguageModes: [.v5]
)
