// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "VolumeControl",
    platforms: [
        // Core Audio process taps need macOS 14.2; the Synchronization
        // module (lock-free gain for the audio thread) needs macOS 15.
        .macOS(.v15)
    ],
    targets: [
        .executableTarget(
            name: "VolumeControl",
            dependencies: ["VolumeControlCore"],
            path: "Sources/VolumeControl"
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
