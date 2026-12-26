// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MacSnip",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "MacSnip", targets: ["MacSnip"])
    ],
    targets: [
        .executableTarget(
            name: "MacSnip",
            path: "Sources/MacSnip",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Carbon"),
                .linkedFramework("Vision"),
                .linkedFramework("CoreImage"),
                .linkedFramework("CoreGraphics")
            ]
        )
    ]
)
