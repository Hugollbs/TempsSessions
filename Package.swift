// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TempsSessions",
    platforms: [.macOS(.v13)],
    targets: [
        // Logique pure (sessions, stockage, stats) : testable sans interface.
        .target(name: "TempsSessionsCore"),
        // L'app elle-même : barre de menu, raccourcis globaux, widget.
        .executableTarget(name: "TempsSessions", dependencies: ["TempsSessionsCore"]),
        .testTarget(name: "TempsSessionsCoreTests", dependencies: ["TempsSessionsCore"]),
    ]
)
