import Blink
import BlinkLayout
import Foundation
import Testing

/// What an output keeps for an item lives exactly as long as the item is in the picture.
struct StageTests {
    final class Log {
        var lines: [String] = []
        /// What the stage said of each box drawn, by its name.
        var told: [String] = []
    }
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
        var stillShowsLast = false

        mutating func start(_ picture: Picture) throws(Failed) { log.lines.append("start") }
        mutating func finish() { log.lines.append("finish") }

        mutating func draw(_ box: Picture.Rectangle, _ difference: Picture.Difference, with kept: inout Texture?)
            throws(Failed)
        {
            let width = box.size.width.points
            if width == failsAt { throw Failed() }
            if kept == nil { kept = Texture("\(Int(width))", log) }
            let said =
                switch difference {
                case .new: "new"
                case .changed(let from): from == .rectangle(box) ? "changed from itself" : "changed"
                case .moved: "moved"
                case .same: "same"
                }
            log.told.append("\(box.identity) \(said)")
            log.lines.append("draw \(Int(width))")
        }
        mutating func draw(_ text: Picture.Text, _ difference: Picture.Difference, with kept: inout Texture?)
            throws(Failed)
        {}
        mutating func draw(_ path: Picture.PaintedPath, _ difference: Picture.Difference, with kept: inout Texture?)
            throws(Failed)
        {}
        mutating func draw(
            _ masked: Picture.Masked, _ difference: Picture.Difference, with kept: inout Texture?,
            on stage: inout Stage<Fake>.Held
        )
            throws(Failed)
        {
            try stage.draw(masked.items, on: &self)
        }
        mutating func draw(
            _ filtered: Picture.Filtered, _ difference: Picture.Difference, with kept: inout Texture?,
            on stage: inout Stage<Fake>.Held
        )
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

    /// The stage compares each item with the last picture and says what it found: what's new, what's the same thing
    /// somewhere else, what's become something else, and what's as it was. What draws compares nothing.
    @Test func theStageSaysWhatsNewWhatMovedAndWhatDidnt() throws {
        let composition = SeenTests.composition {
            Rectangle().size(Size(width: 10, height: 10)).fill(.white).named("slides")
                .at(Track(Point(x: 20, y: 50)).linear(to: Point(x: 150, y: 50), over: .seconds(1)))
            Rectangle().size(Size(width: 20, height: 10)).fill(.white).named("stays").at(Point(x: 100, y: 80))
            Rectangle().size(
                Track(Size(width: 30, height: 10)).linear(to: Size(width: 40, height: 10), over: .seconds(1))
            )
            .fill(.white).named("grows").at(Point(x: 100, y: 20))
        }
        let log = Log()
        var stage = Stage(Fake(log: log))
        func told(at milliseconds: Int64) throws -> [String] {
            log.told = []
            let picture = composition.picture(at: .start + .milliseconds(milliseconds))
            try withEffect(Showing(), by: &stage) { try $0.show(picture) }
            return log.told
        }
        #expect(try told(at: 0) == ["slides new", "stays new", "grows new"])
        #expect(try told(at: 500) == ["slides moved", "stays same", "grows changed"])
        #expect(try told(at: 1500) == ["slides moved", "stays same", "grows changed"])
        // It has stopped: nothing is as it wasn't.
        #expect(try told(at: 1800) == ["slides same", "stays same", "grows same"])
    }

    /// The next picture in a row isn't drawn when it's the last one again, on an output that still shows that.
    @Test func theSamePictureAgainIsntDrawnWhereItStillShows() throws {
        let log = Log()
        var stage = Stage(Fake(log: log))
        func drawn(next picture: Picture) throws -> Bool {
            log.lines = []
            try withEffect(Showing(), by: &stage) { try $0.show(next: picture) }
            return !log.lines.isEmpty
        }
        #expect(try drawn(next: Self.picture([10])))
        // It's handed something new to draw on each time: drawn again.
        #expect(try drawn(next: Self.picture([10])))
        withEffect(Showing(), by: &stage) { $0.output { $0.stillShowsLast = true } }
        #expect(try !drawn(next: Self.picture([10])))
        #expect(try drawn(next: Self.picture([10, 20])))
        // Asked for outright, it's drawn whatever it is.
        log.lines = []
        try withEffect(Showing(), by: &stage) { try $0.show(Self.picture([10, 20])) }
        #expect(!log.lines.isEmpty)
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
