import Blink
import BlinkLayout
import Foundation
import Testing

/// What an output keeps for an item lives exactly as long as the item is in the picture.
struct StageTests {
    final class Log { var lines: [String] = [] }
    struct Failed: Error {}

    /// Something that owns: it says when it's made and when it's freed.
    struct Texture: ~Copyable {
        let name: String
        let log: Log
        init(_ name: String, _ log: Log) {
            (self.name, self.log) = (name, log)
            log.lines.append("make \(name)")
        }
        deinit { log.lines.append("free \(name)") }
    }

    /// Keeps a texture for every box, by how wide it is; has the stage draw what a mask or a filter holds.
    struct Fake: ~Copyable, Output {
        let log: Log
        var failsAt: Double?

        mutating func start(_ picture: Picture) throws(Failed) { log.lines.append("start") }
        mutating func finish() { log.lines.append("finish") }

        mutating func draw(_ box: Picture.Rectangle, with kept: inout Texture?) throws(Failed) {
            let width = box.size.width.points
            if width == failsAt { throw Failed() }
            if kept == nil { kept = Texture("\(Int(width))", log) }
            log.lines.append("draw \(Int(width))")
        }
        mutating func draw(_ text: Picture.Text, with kept: inout Texture?) throws(Failed) {}
        mutating func draw(_ path: Picture.PaintedPath, with kept: inout Texture?) throws(Failed) {}
        mutating func draw(_ masked: Picture.Masked, with kept: inout Texture?, on stage: inout Stage<Fake>.Held)
            throws(Failed)
        {
            try stage.draw(masked.items, on: &self)
        }
        mutating func draw(_ filtered: Picture.Filtered, with kept: inout Texture?, on stage: inout Stage<Fake>.Held)
            throws(Failed)
        {
            // Made from what's behind it: that's drawn again first, as an output that can't look back has it.
            if filtered.filter.readsBehind {
                log.lines.append("behind")
                try stage.draw(before: filtered.identity, on: &self)
                log.lines.append("glass")
            }
        }
    }

    static func picture(_ widths: [Double], masked: [Double] = []) -> Picture {
        func box(_ width: Double) -> some Element {
            Rectangle().size(Size(width: Distance(clamping: width), height: 10)).fill(.white).named("box \(Int(width))")
        }
        return SeenTests.composition {
            for width in widths { box(width) }
            if !masked.isEmpty {
                Group { for width in masked { box(width) } }.mask { Rectangle().fill(.white) }
            }
        }.picture(at: .start)
    }

    @Test func whatsKeptLivesWhileItsItemIsInThePicture() throws {
        let log = Log()
        var stage = Stage(Fake(log: log))
        func drawn(_ picture: Picture) throws -> [String] {
            log.lines = []
            try withEffect(Showing(), by: &stage) { try $0.show(picture) }
            // What left the picture is freed as the next one starts, before anything of it is drawn.
            #expect(log.lines.contains("start") && log.lines.last == "finish")
            return log.lines.filter { $0.hasPrefix("make") || $0.hasPrefix("free") }.sorted()
        }
        #expect(try drawn(Self.picture([10, 20])) == ["make 10", "make 20"])
        #expect(try drawn(Self.picture([20], masked: [30])) == ["free 10", "make 30"])
        #expect(try drawn(Self.picture([20], masked: [30])) == [])
        #expect(try drawn(Self.picture([40])) == ["free 20", "free 30", "make 40"])
        #expect(try drawn(Self.picture([])) == ["free 40"])
    }

    /// A drawing that fails halfway loses nothing of what's still in the picture.
    @Test func aFailedDrawingKeepsWhatsInThePicture() throws {
        let log = Log()
        var stage = Stage(Fake(log: log))
        try withEffect(Showing(), by: &stage) { try $0.show(Self.picture([10, 20, 30])) }
        withEffect(Showing(), by: &stage) { $0.output { $0.failsAt = 20 } }
        log.lines = []
        #expect(throws: Failed.self) {
            try withEffect(Showing(), by: &stage) { try $0.show(Self.picture([10, 20, 30])) }
        }
        #expect(log.lines == ["start", "draw 10", "finish"])
        withEffect(Showing(), by: &stage) { $0.output { $0.failsAt = nil } }
        try withEffect(Showing(), by: &stage) { try $0.show(Self.picture([10, 20, 30])) }
        #expect(!log.lines.contains { $0.hasPrefix("make") || $0.hasPrefix("free") })
    }

    /// Dropping the stage frees all that's kept.
    @Test func droppingTheStageFreesEverything() throws {
        let log = Log()
        do {
            var stage = Stage(Fake(log: log))
            try withEffect(Showing(), by: &stage) { try $0.show(Self.picture([10, 20])) }
            log.lines = []
        }
        #expect(log.lines.sorted() == ["free 10", "free 20"])
    }

    /// What's made from what's behind it gets that drawn again by the stage, whatever it is: the items before it,
    /// in order, and nothing after.
    @Test func whatsBehindAnItemIsDrawnAgainForIt() throws {
        let log = Log()
        var stage = Stage(Fake(log: log))
        let picture = SeenTests.composition {
            Rectangle().size(Size(width: 10, height: 10)).fill(.white)
            Rectangle().size(Size(width: 20, height: 10)).fill(.white)
            Rectangle().size(Size(width: 50, height: 50)).glass()
            Rectangle().size(Size(width: 30, height: 10)).fill(.white)
        }.picture(at: .start)
        try withEffect(Showing(), by: &stage) { try $0.show(picture) }
        #expect(
            log.lines.filter { !$0.hasPrefix("make") } == [
                "start", "draw 10", "draw 20", "behind", "draw 10", "draw 20", "glass", "draw 30", "finish",
            ])
    }

    /// Only a stage goes through a picture's items to draw them: no renderer reads them itself.
    @Test func noRendererReadsItemsItself() throws {
        let sources = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        for folder in [
            "Sources/BlinkVideo", "Sources/BlinkUI", "Sources/BlinkMetal", "WebCanvas/Sources/BlinkWebCanvas",
        ] {
            let files = try FileManager.default.contentsOfDirectory(
                at: sources.appending(path: folder), includingPropertiesForKeys: nil)
            for file in files where file.pathExtension == "swift" {
                #expect(
                    !(try String(contentsOf: file, encoding: .utf8)).contains("@_spi(Reading)"),
                    "\(file.lastPathComponent)")
            }
        }
    }
}
