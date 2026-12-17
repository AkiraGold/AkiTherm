// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "AkiTherm",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(name: "AkiTherm", path: "Sources/AkiTherm")
    ],
    swiftLanguageModes: [.v5]
)
