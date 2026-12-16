// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "Blink",
    platforms: [.macOS(.v26), .iOS(.v26), .visionOS(.v26)],
    products: [
        .library(name: "Blink", targets: ["Blink"]),
        .library(name: "BlinkVideo", targets: ["BlinkVideo"]),
        .library(name: "BlinkWeb", targets: ["BlinkWeb"]),
        .library(name: "BlinkUI", targets: ["BlinkUI"]),
    ],
    dependencies: [
        .package(url: "https://github.com/elementary-swift/elementary.git", from: "0.9.0")
    ],
    targets: [
        // Motion as values: scenes, marks, tracks and cues, and a scene's picture at any frame. Plain Swift, any platform.
        .target(name: "Blink"),
        // A scene as a video: Core Animation drawn offscreen, encoded with AVFoundation. Apple platforms.
        .target(name: "BlinkVideo", dependencies: ["Blink"]),
        // A scene as SVG that animates itself, no JavaScript, for pages built with Elementary. Any platform.
        .target(name: "BlinkWeb", dependencies: ["Blink", .product(name: "Elementary", package: "elementary")]),
        // A scene in SwiftUI, playing or held at a frame. Main actor by default, as SwiftUI is.
        .target(name: "BlinkUI", dependencies: ["Blink"], swiftSettings: [.defaultIsolation(MainActor.self)]),
        // The scene that checks all three: `swift run BlinkDemo video|web|compare|sheets|draft`.
        .executableTarget(
            name: "BlinkDemo",
            dependencies: [
                "Blink", "BlinkVideo", "BlinkWeb", "BlinkUI", .product(name: "Elementary", package: "elementary"),
            ]),
        .testTarget(name: "BlinkTests", dependencies: ["Blink"]),
    ]
)

// Swift 7's language, ahead of it.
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
