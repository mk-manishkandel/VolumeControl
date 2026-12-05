// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "VolumeControl",
    platforms: [
        // Core Audio process taps need macOS 14.2; the Synchronization
        // module (lock-free gain for the audio thread) needs macOS 15.
        .macOS(.v15)
    ],
    dependencies: [
        // Automatic updates. Pinned to 2.10.x: an update framework is part of
        // the trust chain, so new minor versions are taken on purpose.
        .package(url: "https://github.com/sparkle-project/Sparkle", .upToNextMinor(from: "2.10.1")),
    ],
    targets: [
        .executableTarget(
            name: "VolumeControl",
            dependencies: [
                "VolumeControlCore",
                .product(name: "Sparkle", package: "Sparkle"),
            ],
            path: "Sources/VolumeControl",
            linkerSettings: [
                // Sparkle.framework is copied into Contents/Frameworks by
                // scripts/build-app.sh.
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
            ]
        ),
        .target(
            name: "VolumeControlCore",
            path: "Sources/VolumeControlCore"
        ),
        .testTarget(
            name: "VolumeControlCoreTests",
            dependencies: ["VolumeControlCore"],
            path: "Tests/VolumeControlCoreTests"
        )
    ]
)
