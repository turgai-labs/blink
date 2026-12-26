// swift-tools-version: 6.4
import PackageDescription

/// Blink's examples, a package of their own that depends on Blink, as the Composable Architecture keeps its examples:
/// what runs lives here, and Blink's own package holds only its libraries.
let package = Package(
    name: "BlinkExamples",
    platforms: [.macOS(.v27)],
    products: [
        // The demo's scenes: a library, so Xcode can preview them, which it can't do in an executable.
        .library(name: "DemoScenes", targets: ["DemoScenes"])
    ],
    dependencies: [
        .package(name: "blink", path: ".."),
        .package(url: "https://github.com/elementary-swift/elementary.git", from: "0.9.0"),
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.8.2"),
    ],
    targets: [
        .target(
            name: "DemoScenes",
            dependencies: [.product(name: "Blink", package: "blink"), .product(name: "BlinkUI", package: "blink")],
            // Scenes are values: nonisolated, as Blink is. Their previews are SwiftUI's, on the main actor.
            swiftSettings: [.defaultIsolation(nil)],
            // The files in its Resources folder, named for the scenes as it's built: `.geist`, `.horizon`, `.demo`.
            plugins: [.plugin(name: "BlinkResources", package: "blink")]),
        // The scenes rendered into out/: `swift run Render [video] [compare] [sheets] [draft]`.
        .executableTarget(
            name: "Render",
            dependencies: [
                "DemoScenes", .product(name: "Blink", package: "blink"), .product(name: "BlinkVideo", package: "blink"),
                .product(name: "BlinkUI", package: "blink"),
                .product(name: "BlinkLayout", package: "blink"), .product(name: "BlinkCoreText", package: "blink"),
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ],
            swiftSettings: [.defaultIsolation(MainActor.self)]),
        // The scenes as a small site: `swift run Web`, into out/web.
        .executableTarget(
            name: "Web",
            dependencies: [
                "DemoScenes", .product(name: "Blink", package: "blink"),
                .product(name: "BlinkCoreText", package: "blink"),
                .product(name: "BlinkLayout", package: "blink"), .product(name: "BlinkWeb", package: "blink"),
                .product(name: "Elementary", package: "elementary"),
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ]),
    ]
)

// Swift 7's language, ahead of it, as in Blink's own package.
for target in package.targets {
    target.swiftSettings =
        (target.swiftSettings ?? []) + [
            .enableUpcomingFeature("ExistentialAny"),
            .enableUpcomingFeature("ImmutableWeakCaptures"),
            .enableUpcomingFeature("InferIsolatedConformances"),
            .enableUpcomingFeature("InternalImportsByDefault"),
            .enableUpcomingFeature("MemberImportVisibility"),
            .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
        ]
}
