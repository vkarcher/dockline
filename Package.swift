// swift-tools-version: 6.2
import PackageDescription

// The widgets, what they read and their settings: for Dockline itself and for any app that wants them beside the Dock.
let package = Package(
    name: "Dockline",
    defaultLocalization: "fr",
    platforms: [.macOS("27.0")],
    products: [.library(name: "DocklineKit", targets: ["DocklineKit"])],
    dependencies: [.package(url: "https://github.com/vkarcher/omnivolt.git", exact: "0.2.1")],
    targets: [
        .target(name: "DocklineKit", dependencies: [.product(name: "BatterySources", package: "omnivolt")], path: "DocklineKit", swiftSettings: [
            .defaultIsolation(MainActor.self),
            .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
            .enableUpcomingFeature("InferIsolatedConformances"),
        ]),
    ]
)
