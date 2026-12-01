// swift-tools-version: 5.10

import PackageDescription

let package = Package(
    name: "CameraHelperWindow",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(
            name: "CameraHelperWindow",
            targets: ["CameraHelperWindow"]
        )
    ],
    targets: [
        .executableTarget(
            name: "CameraHelperWindow"
        )
    ],
    swiftLanguageVersions: [.v5]
)
