import ArgumentParser
import Blink
import BlinkCoreText
import BlinkLayout
import BlinkWeb
import DemoScenes
import Elementary
import Foundation

/// Writes the examples as a small site into `out/web`.
@main
struct Web: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Writes the examples as a small site into out/web: open out/web/index.html.")

    func run() throws { try Site.write() }
}

/// The examples as a small site: an index of the scenes, each scene's SVG with controls to play, pause and scrub
/// it, and the demo's video beside its SVG. The scenes' SVG needs no JavaScript; only the controls use it.
enum Site {
    static let out = URL(filePath: "out/web", directoryHint: .isDirectory)

    /// A scene on the site: the name of its page, its title, and the scene.
    struct Entry {
        let page: String
        let title: String
        let scene: Blink.Scene
    }

    static func write() throws {
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let typeface = Demo.geist
        let entries = [
            Entry(page: "demo", title: "The demo", scene: Demo(label: "Web", typeface: typeface).scene),
            Entry(page: "line-following", title: "A line following a box", scene: LineFollowing().scene),
            Entry(
                page: "gallery", title: "What Blink draws",
                scene: Gallery(typeface: typeface, horizon: Gallery.horizon).scene),
            Entry(
                page: "intro", title: "Turgai, filled with the steppe",
                scene: Intro(typeface: typeface, pictures: try Intro.steppe()).scene),
            Entry(
                page: "bounce", title: "Say what moves, it plays",
                scene: Bounce(typeface: typeface).scene),
        ]
        for entry in entries {
            try write(ScenePage(entry: entry), as: "\(entry.page).html")
        }
        try write(
            ComparePage(
                composition: Composition(
                    Demo(label: "Web, no JavaScript", typeface: typeface).scene, measure: .coreText)),
            as: "compare.html")
        try write(IndexPage(entries: entries), as: "index.html")
        print("out/web: index.html, compare.html and \(entries.count) scenes")
        // The bounce as a drawing by itself, a file anything that shows a picture can show: the README does. It plays
        // once and holds its last picture, so a page that shows it has nothing left to draw after.
        try SVGRenderer.drawing(of: Composition(Bounce(typeface: typeface).scene, measure: .coreText), playing: .once)
            .write(to: URL(filePath: "bounce.svg"), atomically: true, encoding: .utf8)
        print("bounce.svg: the bounce as one drawing")
    }

    private static func write(_ page: some HTMLDocument, as name: String) throws {
        try page.render().write(to: out.appending(path: name), atomically: true, encoding: .utf8)
    }

    static let style = """
        <style>
        body { margin: 0; background: #09151e; color: #eef4f3; font: 500 17px system-ui, -apple-system, sans-serif; }
        main { max-width: 1500px; margin: 0 auto; padding: 32px; display: grid; gap: 24px; }
        h1 { font-size: 28px; margin: 0; } a { color: #79a7ff; }
        figure { margin: 0; } figcaption { color: #a0b7bf; margin-top: 8px; }
        svg, video { width: 100%; height: auto; display: block; border-radius: 12px; }
        .controls { display: flex; gap: 12px; align-items: center; font-variant-numeric: tabular-nums; color: #a0b7bf; }
        .controls input { flex: 1; }
        </style>
        """
}

/// The scenes, each a link to its page.
struct IndexPage: HTMLDocument {
    let entries: [Site.Entry]

    var title: String { "Blink examples" }
    var lang: String { "en" }
    var head: some HTML {
        meta(.name(.viewport), .content("width=device-width, initial-scale=1"))
        HTMLRaw(Site.style)
    }
    var body: some HTML {
        main {
            h1 { "Blink examples" }
            ul {
                for entry in entries {
                    li { a(.href("\(entry.page).html")) { entry.title } }
                }
                li { a(.href("compare.html")) { "The demo's video beside its SVG" } }
            }
        }
    }
}

/// A scene's SVG with controls: play and pause, a scrubber, and the moment and frame showing. The controls drive
/// SVG's own clock, so scrubbing shows exactly what the page would show at that moment.
struct ScenePage: HTMLDocument {
    let entry: Site.Entry

    var title: String { entry.title }
    var lang: String { "en" }
    var head: some HTML {
        meta(.name(.viewport), .content("width=device-width, initial-scale=1"))
        HTMLRaw(Site.style)
    }
    var body: some HTML {
        main {
            h1 { entry.title }
            // One drawing, as the controls drive its clock.
            HTMLRaw(SVGRenderer.drawing(of: Composition(entry.scene, measure: .coreText)))
            HTMLRaw(
                """
                <div class="controls">
                <button id="play">Pause</button>
                <input id="time" type="range" min="0" max="\(entry.scene.length.seconds)" step="0.001" value="0">
                <span id="shown"></span>
                </div>
                <script>
                const svg = document.querySelector('svg'), time = document.getElementById('time');
                const play = document.getElementById('play'), shown = document.getElementById('shown');
                const length = \(entry.scene.length.seconds), rate = \(entry.scene.rate.perSecond), frames = \(entry.scene.frames.count);
                function show() {
                    const moment = svg.getCurrentTime() % length;
                    if (!svg.animationsPaused()) time.value = moment;
                    shown.textContent = moment.toFixed(2) + ' s · frame ' + Math.min(Math.floor(moment * rate), frames - 1);
                    requestAnimationFrame(show);
                }
                time.addEventListener('input', () => {
                    svg.pauseAnimations(); svg.setCurrentTime(Number(time.value)); play.textContent = 'Play';
                });
                play.addEventListener('click', () => {
                    if (svg.animationsPaused()) { svg.unpauseAnimations(); play.textContent = 'Pause'; }
                    else { svg.pauseAnimations(); play.textContent = 'Play'; }
                });
                requestAnimationFrame(show);
                </script>
                """)
            a(.href("index.html")) { "All examples" }
        }
    }
}

/// The demo's video beside its SVG, both looping: one scene, drawn twice. Render writes the video.
struct ComparePage: HTMLDocument {
    let composition: Composition

    var title: String { "Blink: one scene, two outputs" }
    var lang: String { "en" }
    var head: some HTML {
        meta(.name(.viewport), .content("width=device-width, initial-scale=1"))
        HTMLRaw(Site.style + "<style>main { grid-template-columns: 1fr 1fr; } h1 { grid-column: 1 / -1; }</style>")
    }
    var body: some HTML {
        main {
            h1 { "One scene in Swift, drawn twice" }
            figure {
                HTMLRaw("<video src=\"../demo.mp4\" autoplay loop muted playsinline></video>")
                figcaption { "Core Animation → demo.mp4, from Render" }
            }
            figure {
                SceneSVG(composition)
                figcaption { "SVG in this page, no JavaScript" }
            }
        }
    }
}
