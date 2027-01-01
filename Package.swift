// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TurnSignal",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "TurnSignalCore", targets: ["TurnSignalCore"]),
        .executable(name: "turnsignal-hook", targets: ["turnsignal-hook"]),
    ],
    targets: [
        .target(name: "TurnSignalCore"),
        .executableTarget(name: "turnsignal-hook", dependencies: ["TurnSignalCore"]),
        .testTarget(name: "TurnSignalCoreTests", dependencies: ["TurnSignalCore", "turnsignal-hook"]),
    ]
)

// The app itself needs AppKit and SwiftUI. Leaving it out elsewhere lets the rest build and be tested on Linux.
#if os(macOS)
    package.products.append(.executable(name: "TurnSignalApp", targets: ["TurnSignalApp"]))
    package.targets.append(.executableTarget(name: "TurnSignalApp", dependencies: ["TurnSignalCore"]))
    package.targets.append(
        .testTarget(name: "TurnSignalAppTests", dependencies: ["TurnSignalCore", "TurnSignalApp"]))
#endif
