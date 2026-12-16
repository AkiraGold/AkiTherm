// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "MiniFanBar",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(name: "MiniFanBar", path: "Sources/MiniFanBar")
    ],
    swiftLanguageModes: [.v5]
)
