// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "TuxBoxMac",
    defaultLocalization: "en",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "TuxBoxCore", targets: ["TuxBoxCore"]),
        .executable(name: "TuxBoxDriver", targets: ["TuxBoxDriver"]),
        .executable(name: "TuxBoxVirtualHIDHelper", targets: ["TuxBoxVirtualHIDHelper"]),
        .executable(name: "TuxBoxApp", targets: ["TuxBoxApp"]),
    ],
    targets: [
        .target(
            name: "TuxBoxCore",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("CoreBluetooth"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("IOKit"),
            ]
        ),
        .executableTarget(
            name: "TuxBoxDriver",
            dependencies: ["TuxBoxCore"]
        ),
        .executableTarget(
            name: "TuxBoxVirtualHIDHelper",
            dependencies: ["TuxBoxCore"]
        ),
        .executableTarget(
            name: "TuxBoxApp",
            dependencies: ["TuxBoxCore"],
            resources: [.process("Resources")]
        ),
        .testTarget(
            name: "TuxBoxCoreTests",
            dependencies: ["TuxBoxCore"]
        ),
    ],
    swiftLanguageModes: [.v5]
)
