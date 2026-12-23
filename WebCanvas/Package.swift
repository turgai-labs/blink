// swift-tools-version: 6.4
import PackageDescription

/// Blink in a web page: scenes drawn on a canvas by Blink itself, as Embedded Swift in WebAssembly. A package of its
/// own, so Blink's main package needs neither JavaScriptKit nor the macros it brings.
let package = Package(
    name: "BlinkWebCanvas",
    platforms: [.macOS(.v26)],
    products: [.library(name: "BlinkWebCanvas", targets: ["BlinkWebCanvas"])],
    dependencies: [
        .package(name: "blink", path: ".."),
        .package(url: "https://github.com/swiftwasm/JavaScriptKit.git", exact: "0.65.0"),
    ],
    targets: [
        // A picture drawn on a browser's canvas, through the canvas's own calls. WebAssembly only.
        .target(
            name: "BlinkWebCanvas",
            dependencies: [
                .product(name: "Blink", package: "blink"), .product(name: "BlinkLayout", package: "blink"),
                .product(name: "BlinkGlassMap", package: "blink"), "JavaScriptKit",
                .product(name: "JavaScriptEventLoop", package: "JavaScriptKit"),
            ],
            // The one file of JavaScript the bindings ship with, which BridgeJS copies and SwiftPM doesn't build.
            exclude: ["JavaScript"],
            swiftSettings: [.enableExperimentalFeature("Extern")],
            plugins: [.plugin(name: "BridgeJS", package: "JavaScriptKit")]),
        // The demo's scenes: plain Swift, built both where they're measured and where they're drawn.
        .target(name: "WebCanvasScenes", dependencies: [.product(name: "Blink", package: "blink")]),
        // Measures the scenes' text with Core Text and writes the answers as Swift for the demo. Runs on a Mac.
        .executableTarget(
            name: "MeasureScenes",
            dependencies: [
                "WebCanvasScenes", .product(name: "BlinkLayout", package: "blink"),
                .product(name: "BlinkCoreText", package: "blink"),
            ]),
        // The same scenes as the video, SwiftUI and SVG outputs draw them: what the canvas is compared with. Runs on
        // a Mac.
        .executableTarget(
            name: "ReferenceStills",
            dependencies: [
                "WebCanvasScenes", .product(name: "Blink", package: "blink"),
                .product(name: "BlinkVideo", package: "blink"), .product(name: "BlinkUI", package: "blink"),
                .product(name: "BlinkWeb", package: "blink"), .product(name: "BlinkCoreText", package: "blink"),
            ],
            swiftSettings: [.defaultIsolation(MainActor.self)]),
        // The scenes in a page: `swift package --swift-sdk <embedded wasm> js -c release`.
        .executableTarget(
            name: "WebCanvasDemo",
            dependencies: [
                "BlinkWebCanvas", "WebCanvasScenes", .product(name: "BlinkLayout", package: "blink"), "JavaScriptKit",
            ],
            swiftSettings: [.enableExperimentalFeature("Extern")],
            // Embedded Swift links its Unicode tables only when asked. WebAssembly's stack is 64 KB unless said, which one
            // of Swift's own functions takes all of; it's put first in memory, so running out of it stops the page's
            // program there rather than writing over what's next to it.
            linkerSettings: [
                .unsafeFlags([
                    "-Xlinker", "-lswiftUnicodeDataTables", "-Xlinker", "-z", "-Xlinker", "stack-size=1048576",
                    "-Xlinker", "--stack-first", "-Xlinker", "--global-base=1048576",
                ])
            ],
            plugins: [.plugin(name: "BridgeJS", package: "JavaScriptKit")]),
    ]
)
