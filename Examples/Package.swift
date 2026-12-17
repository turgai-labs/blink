// swift-tools-version: 6.4
import PackageDescription

/// Blink's examples, a package of their own that depends on Blink, as the Composable Architecture keeps its examples:
/// what runs lives here, and Blink's own package holds only its libraries.
let package = Package(
    name: "BlinkExamples",
    platforms: [.macOS(.v26)],
    products: [
        // The demo's scenes: a library, so Xcode can preview them, which it can't do in an executable.
        .library(name: "DemoScenes", targets: ["DemoScenes"])
    ],
    dependencies: [
        .package(path: ".."),
        .package(url: "https://github.com/elementary-swift/elementary.git", from: "0.9.0"),
    ],
    targets: [
        .target(
            name: "DemoScenes",
            dependencies: [.product(name: "Blink", package: "blink"), .product(name: "BlinkUI", package: "blink")],
            swiftSettings: [.defaultIsolation(MainActor.self)]),
        // The scenes made into everything Blink makes: `swift run BlinkDemo video|web|compare|sheets|draft`.
        .executableTarget(
            name: "BlinkDemo",
            dependencies: [
                "DemoScenes",
                .product(name: "Blink", package: "blink"), .product(name: "BlinkCoreText", package: "blink"),
                .product(name: "BlinkLayout", package: "blink"), .product(name: "BlinkVideo", package: "blink"),
                .product(name: "BlinkWeb", package: "blink"), .product(name: "BlinkUI", package: "blink"),
                .product(name: "Elementary", package: "elementary"),
            ],
            swiftSettings: [.defaultIsolation(MainActor.self)]),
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
