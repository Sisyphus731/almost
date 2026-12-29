// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "almost",
    platforms: [
        .macOS("26.0")
    ],
    products: [
        .executable(name: "almost", targets: ["almost"])
    ],
    targets: [
        .systemLibrary(
            name: "HIDEventSystem",
            path: "Sources/HIDEventSystem"
        ),
        .executableTarget(
            name: "almost",
            dependencies: ["HIDEventSystem"],
            path: "Sources/almost",
            resources: [
                .copy("Resources/ShutterSounds")
            ]
        ),
        .testTarget(
            name: "almostTests",
            dependencies: ["almost"],
            path: "Tests/almostTests",
            swiftSettings: [
                .unsafeFlags([
                    "-plugin-path",
                    "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing"
                ])
            ]
        )
    ]
)
