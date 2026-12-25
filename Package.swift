// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Eddy",
    platforms: [.macOS("26.0")],
    targets: [
        // Reading logs, pricing and aggregation. No UI.
        .target(name: "EddyCore", swiftSettings: [.unsafeFlags(["-O"], .when(configuration: .debug))]),
        // How limits look, shared by the app and the widget.
        .target(name: "LimitViews", dependencies: ["EddyCore"]),
        .executableTarget(name: "Eddy", dependencies: ["EddyCore", "LimitViews"]),
        // The widget. build.sh wraps it in the extension bundle that macOS expects.
        .executableTarget(name: "EddyWidget", dependencies: ["EddyCore", "LimitViews"], swiftSettings: [.unsafeFlags(["-application-extension"])],
                          linkerSettings: [.unsafeFlags(["-Xlinker", "-application_extension", "-Xlinker", "-e", "-Xlinker", "_NSExtensionMain"])]),
        // Prints totals as JSON, for checking the numbers outside the app.
        .executableTarget(name: "eddy-check", dependencies: ["EddyCore"]),
        .testTarget(name: "EddyCoreTests", dependencies: ["EddyCore"]),
    ],
    swiftLanguageModes: [.v5]
)
