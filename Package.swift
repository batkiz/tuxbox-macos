// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "TuxBoxMac",
    defaultLocalization: "en",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "TuxBoxCore", targets: ["TuxBoxCore"]),
        .executable(name: "TuxBoxApp", targets: ["TuxBoxApp"])
    ],
    targets: [
        .target(name: "TuxBoxCore"),
        .executableTarget(name: "TuxBoxApp", dependencies: ["TuxBoxCore"], resources: [.process("Resources")]),
        .testTarget(name: "TuxBoxCoreTests", dependencies: ["TuxBoxCore"]),
        .testTarget(name: "TuxBoxAppTests", dependencies: ["TuxBoxApp", "TuxBoxCore"])
    ],
    swiftLanguageModes: [.v5]
)
