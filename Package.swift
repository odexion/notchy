// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Notchy",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Notchy", targets: ["Notchy"]),
        // Loaded by /usr/bin/perl at runtime, never linked into the app.
        .library(name: "MediaBridge", type: .dynamic, targets: ["MediaBridge"]),
    ],
    targets: [
        .executableTarget(
            name: "Notchy",
            path: "Sources/Notchy",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "NotchyTests",
            dependencies: ["Notchy"],
            path: "Tests/NotchyTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "MediaBridge",
            path: "Sources/MediaBridge",
            cSettings: [.unsafeFlags(["-fobjc-arc"])]
        ),
    ]
)
