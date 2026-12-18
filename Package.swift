// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Stacker",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Stacker", targets: ["Stacker"]),
    ],
    targets: [
        // Pure logic (group tree, persistence, change detection). No AppKit; fully unit-tested.
        .target(
            name: "StackerCore",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // The menu bar app itself.
        .executableTarget(
            name: "Stacker",
            dependencies: ["StackerCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "StackerCoreTests",
            dependencies: ["StackerCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
