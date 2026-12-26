// swift-tools-version: 6.4
import PackageDescription

// BlinkUI's glass shader, which SwiftUI runs: building it needs Xcode's Metal Toolchain. Where there's no SwiftUI,
// BlinkUI is empty and the shader is left out.
#if canImport(Darwin)
    let glassShader: (resources: [Resource], exclude: [String]) = ([.process("Glass.metal")], [])
#else
    let glassShader: (resources: [Resource], exclude: [String]) = ([], ["Glass.metal"])
#endif

let package = Package(
    name: "Blink",
    platforms: [.macOS(.v27), .iOS(.v27), .visionOS(.v27)],
    products: [
        .library(name: "Blink", targets: ["Blink"]),
        .library(name: "BlinkLayout", targets: ["BlinkLayout"]),
        .library(name: "BlinkCoreText", targets: ["BlinkCoreText"]),
        .library(name: "BlinkVideo", targets: ["BlinkVideo"]),
        .library(name: "BlinkWeb", targets: ["BlinkWeb"]),
        .library(name: "BlinkUI", targets: ["BlinkUI"]),
        .library(name: "BlinkGlassMap", targets: ["BlinkGlassMap"]),
        .plugin(name: "BlinkResources", targets: ["BlinkResources"]),
    ],
    dependencies: [
        .package(url: "https://github.com/elementary-swift/elementary.git", from: "0.9.0")
    ],
    targets: [
        // Motion as values: scenes, elements, tracks and cues, and a scene's still at any moment. Plain Swift, any
        // platform; nothing about rendering.
        .target(name: "Blink", swiftSettings: [.defaultIsolation(nil)]),
        // Where elements go and how big they are, the same for every renderer, given how big its engine makes text.
        // Plain Swift, any platform.
        // Its tokens for what's done outside can't leave their scopes, which the compiler checks with lifetimes.
        .target(
            name: "BlinkLayout", dependencies: ["Blink"],
            swiftSettings: [.defaultIsolation(nil), .enableExperimentalFeature("Lifetimes")]),
        // Text as Core Text draws and measures it, for the renderers on Apple platforms.
        .target(name: "BlinkCoreText", dependencies: ["BlinkLayout"], swiftSettings: [.defaultIsolation(nil)]),
        // Videos' frames and sound as AVFoundation decodes and mixes them, for the renderers on Apple platforms.
        .target(name: "BlinkAVFoundation", dependencies: ["BlinkLayout"], swiftSettings: [.defaultIsolation(nil)]),
        // Glass drawn with Metal, for the renderers on Apple platforms: the video and SwiftUI.
        .target(
            name: "BlinkMetal", dependencies: ["BlinkLayout", "BlinkGlassMap"], swiftSettings: [.defaultIsolation(nil)]),
        // The glass map from a shape's outline, in the standard library only: every output draws glass with it.
        .target(name: "BlinkGlassMap", dependencies: ["BlinkLayout"], swiftSettings: [.defaultIsolation(nil)]),
        // A scene as a video: Core Animation drawn offscreen, encoded with AVFoundation. Apple platforms. Nonisolated: it
        // renders in the isolation of whoever calls it.
        .target(
            name: "BlinkVideo",
            dependencies: ["BlinkLayout", "BlinkCoreText", "BlinkAVFoundation", "BlinkMetal", "BlinkGlassMap"],
            swiftSettings: [.defaultIsolation(nil)]),
        // A scene as SVG that animates itself, no JavaScript, for pages built with Elementary. Any platform.
        .target(
            name: "BlinkWeb",
            dependencies: ["BlinkLayout", "BlinkGlassMap", .product(name: "Elementary", package: "elementary")],
            swiftSettings: [.defaultIsolation(nil)]),
        // A scene in SwiftUI, playing or held at a frame. Main actor by default, as SwiftUI is.
        .target(
            name: "BlinkUI", dependencies: ["BlinkLayout", "BlinkCoreText", "BlinkAVFoundation", "BlinkGlassMap"],
            exclude: glassShader.exclude, resources: glassShader.resources,
            swiftSettings: [.defaultIsolation(MainActor.self)]),
        // The files in a target's `Resources` folder as values scenes name, `.geist`, `.hero`: each read and checked as
        // the target is built, so a file that's missing or isn't what it says doesn't build, and its name can't fail.
        .plugin(name: "BlinkResources", capability: .buildTool(), dependencies: ["BlinkResourcesTool"]),
        // What the plugin runs: it reads the files with Blink's own code and writes the Swift that names them.
        .executableTarget(name: "BlinkResourcesTool", dependencies: ["Blink"], swiftSettings: [.defaultIsolation(nil)]),
        .testTarget(
            name: "BlinkTests",
            dependencies: [
                "Blink", "BlinkLayout", "BlinkAVFoundation", "BlinkCoreText", "BlinkVideo", "BlinkWeb", "BlinkUI",
                "BlinkGlassMap",
            ]),
    ]
)

// Swift 7's language, ahead of it.
// A plugin isn't built with these: it takes no settings.
for target in package.targets where target.type != .plugin {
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
