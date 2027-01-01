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
