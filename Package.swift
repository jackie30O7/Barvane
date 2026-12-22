// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Barvane",
    platforms: [.macOS("27.0")],
    targets: [
        // Logic that does not need a UI: the menu bar list, switches, Accessibility.
        .target(name: "BarvaneCore"),
        // The menu bar app itself.
        .executableTarget(name: "Barvane", dependencies: ["BarvaneCore"]),
        // Command Line Tools ship without XCTest, so tests are a plain executable:
        // `swift run BarvaneTests`, exit code 0 = all passed.
        .executableTarget(name: "BarvaneTests", dependencies: ["BarvaneCore"]),
    ]
)
