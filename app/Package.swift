// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Pendel",
    platforms: [
        .macOS(.v14)
    ],
    targets: [
        .executableTarget(
            name: "Pendel",
            path: "Sources/Pendel",
            resources: [
                .copy("Resources/bmc-button.png")
            ]
        )
    ]
)
