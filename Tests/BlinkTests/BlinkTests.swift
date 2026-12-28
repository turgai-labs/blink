import Blink
import BlinkWeb
import Foundation
import Testing

@_spi(Reading) @testable import BlinkLayout

struct TrackTests {
    let track = Track<Double>(0).hold(for: .seconds(1)).linear(to: 10, over: .seconds(2)).spring(
        to: 20, over: .seconds(1))

    @Test func holdsThenMoves() {
        #expect(track.value(at: .milliseconds(500)) == 0)
        #expect(track.value(at: .seconds(2)) == 5)
        #expect(track.value(at: .seconds(3)) == 10)
    }

    @Test func endsAtItsLastValue() {
        #expect(track.value(at: .seconds(4)) == 20)
        #expect(track.value(at: .seconds(99)) == 20)
    }

    @Test func holdsUntilACue() {
        let late = Track<Double>(1).hold(until: Cue("go", at: .seconds(5))).linear(to: 2, over: .seconds(1))
        #expect(late.value(at: .milliseconds(4900)) == 1)
        #expect(late.value(at: .milliseconds(5500)) == 1.5)
    }

    @Test func aBentMoveGoesThroughTheMiddleOfItsCurve() {
        let arc = Track(Point(x: 0, y: 0)).move(
            to: Point(x: 100, y: 0), through: Point(x: 50, y: 100), over: .seconds(1))
        // A quadratic Bézier is halfway between the middle of its two legs at its middle: (50, 50) here.
        #expect(arc.value(at: .milliseconds(500)) == Point(x: 50, y: 50))
        #expect(arc.value(at: .seconds(1)) == Point(x: 100, y: 0))
    }

    @Test func aSmoothCourseHitsEachStop() {
        let course = Track<Double>(0).smooth(through: [
            .init(10, after: .seconds(1)), .init(4, after: .seconds(2)), .init(8, after: .seconds(1)),
        ])
        #expect(course.value(at: .seconds(1)) == 10)
        #expect(course.value(at: .seconds(3)) == 4)
        #expect(course.value(at: .seconds(4)) == 8)
    }

    @Test func speedCarriesAcrossASmoothCoursesStops() {
        let course = Track<Double>(0).smooth(through: [
            .init(10, after: .seconds(1)), .init(4, after: .seconds(2)), .init(8, after: .seconds(1)),
        ])
        let (h, joint) = (0.0001, 1.0)
        func speed(_ from: Double, _ to: Double) -> Double {
            (course.value(at: .seconds(to)) - course.value(at: .seconds(from)))
                / (to - from)
        }
        // The same speed arriving at the stop as leaving it: no corner.
        #expect(abs(speed(joint - h, joint) - speed(joint, joint + h)) < 0.01)
        // A straight chain of moves turns a corner there instead.
        let chain = Track<Double>(0).linear(to: 10, over: .seconds(1)).linear(to: 4, over: .seconds(2))
        let arriving = (chain.value(at: .seconds(1)) - chain.value(at: .seconds(1 - h))) / h
        let leaving = (chain.value(at: .seconds(1 + h)) - chain.value(at: .seconds(1))) / h
        #expect(abs(arriving - leaving) > 1)
    }

    @Test func springsOvershootThenSettle() {
        let values = (0...100).map { track.value(at: .seconds(3 + Double($0) / 100)) }
        #expect(values.contains { $0 > 20 })
        #expect(values.last == 20)
    }
}

/// Laying scenes out, with text 10 points wide a character and 20 high, so every place can be worked out by hand.
struct CompositionTests {
    /// Lines break at each `\n` and wrap between words to the width given.
    static var measure: Measure {
        Measure { string, _, width in
            string.split(separator: "\n", omittingEmptySubsequences: false).flatMap { paragraph in
                let words = paragraph.split(separator: " ").map(String.init)
                let lines = words.reduce(into: [String]()) { lines, word in
                    if let last = lines.last, let width, Double(last.count + 1 + word.count) * 10 <= width.points {
                        lines[lines.count - 1] = last + " " + word
                    } else {
                        lines.append(word)
                    }
                }
                return (lines.isEmpty ? [""] : lines).map {
                    Measure.Line(
                        $0, size: Size(width: Distance(clamping: Double($0.count) * 10), height: 20), baseline: 15,
                        offsets: (0...$0.count).map { Double($0) * 10 })
                }
            }
        }
    }

    func items(_ scene: Scene, at moment: Moment = .start) -> [Picture.Item] {
        Composition(scene, measure: Self.measure).picture(at: moment).items.all
    }
    func boxes(_ scene: Scene, at moment: Moment = .start) -> [Picture.Rectangle] {
        items(scene, at: moment).compactMap { if case .rectangle(let rectangle) = $0 { rectangle } else { nil } }
    }
    func texts(_ scene: Scene, at moment: Moment = .start) -> [Picture.Text] {
        items(scene, at: moment).compactMap { if case .text(let text) = $0 { text } else { nil } }
    }

    @Test func aStackPlacesItsElementsSideBySideSpacedApartInTheMiddleOfTheScene() {
        let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(1)) {
            Stack(.horizontal, spacing: 10) {
                Text("ab")
                Text("abcd")
            }
        }
        // The stack is 20 + 10 + 40 = 70 wide, from 465 to 535.
        #expect(texts(scene).map(\.center) == [Point(x: 475, y: 250), Point(x: 515, y: 250)])
        #expect(
            texts(scene).map(\.identity.description) == ["stack-0 › shape-0 › line-0", "stack-0 › shape-1 › line-0"])
    }

    @Test func aVerticalStackLinesItsElementsUpByItsAlignment() {
        let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(1)) {
            Stack(.vertical(alignment: .leading), spacing: 10) {
                Text("ab")
                Text("abcd")
            }
        }
        // The stack is 40 wide and 20 + 10 + 20 = 50 high, from (480, 225); both lines start at its leading edge.
        #expect(texts(scene).map(\.center) == [Point(x: 490, y: 235), Point(x: 500, y: 265)])
    }

    @Test func aGroupIsLaidOutAsWhatItHoldsAndGivesEachOfThemWhatItsGiven() {
        let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(1)) {
            Stack(.horizontal, spacing: 10) {
                Group {
                    Text("ab")
                    Text("abcd")
                }
                .opacity(0.5)
            }
        }
        // As if the group weren't there: two texts in the stack, each faded.
        #expect(texts(scene).map(\.center) == [Point(x: 475, y: 250), Point(x: 515, y: 250)])
        #expect(texts(scene).map(\.opacity) == [0.5, 0.5])
        #expect(
            texts(scene).map(\.identity.description) == ["stack-0 › shape-0 › line-0", "stack-0 › shape-1 › line-0"])
    }

    @Test func aLayeredStackPlacesWhatItHoldsByItsAlignment() {
        let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(1)) {
            Stack(.layered(alignment: .topLeading)) {
                Rectangle().size(Size(width: 100, height: 50))
                Text("ab")
            }
        }
        // As big as its box, from (450, 225); the text at its top leading corner.
        #expect(texts(scene).map(\.center) == [Point(x: 460, y: 235)])
    }

    @Test func aBackgroundFillsTheFrameItsPaddingMakes() {
        let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(1)) {
            Text("ab").padding(5).background(Rectangle().fill(.white))
        }
        #expect(boxes(scene).map(\.size) == [Size(width: 30, height: 30)])
        #expect(boxes(scene).map(\.center) == [Point(x: 500, y: 250)])
        #expect(texts(scene).map(\.center) == [Point(x: 500, y: 250)])
    }

    @Test func aModifierAppliesToWhatComesBeforeIt() {
        let faded = Scene(size: Size(width: 1000, height: 500), length: .seconds(1)) {
            Text("ab").opacity(0.5).padding(5).background(Rectangle())
        }
        #expect(boxes(faded).map(\.opacity) == [1])
        #expect(texts(faded).map(\.opacity) == [0.5])

        let all = Scene(size: Size(width: 1000, height: 500), length: .seconds(1)) {
            Text("ab").padding(5).background(Rectangle()).opacity(0.5)
        }
        #expect(boxes(all).map(\.opacity) == [0.5])
        #expect(texts(all).map(\.opacity) == [0.5])

        let twice = Scene(size: Size(width: 1000, height: 500), length: .seconds(1)) {
            Text("ab").padding(5).padding(5).background(Rectangle())
        }
        #expect(boxes(twice).map(\.size) == [Size(width: 40, height: 40)])
    }

    @Test func anElementGoesWhereAnotherIsFromItsPlaceInAStackAlongATrack() {
        let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(2)) {
            Rectangle().size(Size(width: 10, height: 10)).at(Point(x: 100, y: 100)).named("target")
            Stack(.horizontal) {
                Text("ab")
                    .at(
                        Track(Placement.inLayout).hold(for: .seconds(1)).linear(
                            to: .place(of: "target"), over: .seconds(1)))
            }
            .at(Point(x: 500, y: 250))
        }
        #expect(texts(scene, at: .seconds(0)).map(\.center) == [Point(x: 500, y: 250)])
        #expect(texts(scene, at: .milliseconds(1500)).map(\.center) == [Point(x: 300, y: 175)])
        #expect(texts(scene, at: .seconds(2)).map(\.center) == [Point(x: 100, y: 100)])

        // Nothing between them moves, so the course stays a track, which the web draws exactly.
        let stack = Composition(scene, measure: Self.measure).layers[1]
        guard case .group(let held) = stack.content, case .own(.track) = held[0].position.storage else {
            Issue.record("the text's course isn't a track")
            return
        }
    }

    @Test func anElementFollowsAnotherThroughAMovingParent() {
        let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(2)) {
            Rectangle().size(Size(width: 10, height: 10)).at(Point(x: 100, y: 100)).named("target")
            // The second placement wraps the text in a parent that moves, as SwiftUI's modifiers wrap.
            Text("ab")
                .at(.place(of: "target"))
                .at(Track(Point(x: 500, y: 250)).linear(to: Point(x: 700, y: 250), over: .seconds(2)))
        }
        // The parent moves under the text, yet the text stays on the target.
        #expect(texts(scene, at: .seconds(0)).map(\.center) == [Point(x: 100, y: 100)])
        #expect(texts(scene, at: .seconds(1)).map(\.center) == [Point(x: 100, y: 100)])
    }

    @Test func aRunShowsFromItsStartUntilItsCutOnItsOwnTime() {
        let scene = Scene(length: .seconds(4)) {
            Run(from: .seconds(1), end: .after(.seconds(2))) {
                Rectangle().size(Track(Size.zero).linear(to: Size(width: 10, height: 10), over: .seconds(1)))
            }
        }
        #expect(boxes(scene, at: .milliseconds(500)).isEmpty)
        #expect(boxes(scene, at: .milliseconds(1500)).map(\.size) == [Size(width: 5, height: 5)])
        #expect(boxes(scene, at: .milliseconds(3500)).isEmpty)
    }

    @Test func aLayeredStackMovesAndScalesWhatItHoldsAsOne() {
        let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(1)) {
            Stack(.layered) {
                RoundedRectangle(cornerRadius: 4).size(Size(width: 10, height: 20)).at(Point(x: 5, y: 0))
            }
            .at(Point(x: 100, y: 100))
            .scale(2)
        }
        let box = boxes(scene).first
        // The stack is as big as its box, 10 by 20, with its top left at (95, 90) before scaling around its middle.
        #expect(box?.center == Point(x: 100, y: 80))
        #expect(box?.size == Size(width: 20, height: 40))
        #expect(box?.radius == 8)
    }

    @Test func aFrameHasItsOwnSizeAndPlacesWhatItHoldsByItsAlignment() {
        let centred = Scene(size: Size(width: 1000, height: 500), length: .seconds(1)) {
            Text("ab").frame(width: 100, height: 50).background(Rectangle())
        }
        #expect(boxes(centred).map(\.size) == [Size(width: 100, height: 50)])
        #expect(texts(centred).map(\.center) == [Point(x: 500, y: 250)])

        // The frame runs from 450 to 550 across; the 20-wide text sits at its leading edge.
        let leading = Scene(size: Size(width: 1000, height: 500), length: .seconds(1)) {
            Text("ab").frame(width: 100, height: 50, alignment: .leading)
        }
        #expect(texts(leading).map(\.center) == [Point(x: 460, y: 250)])
    }

    @Test func textWrapsToTheWidthItsOffered() {
        let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(1)) {
            Text("aa bb cc").frame(width: 50)
        }
        // "aa bb" fills the 50 points; "cc" wraps. The text is 50 by 40, from (475, 230).
        #expect(texts(scene).map(\.string) == ["aa bb", "cc"])
        #expect(texts(scene).map(\.center) == [Point(x: 500, y: 240), Point(x: 485, y: 260)])
    }

    @Test func linesBreakAtNewlinesAndLineUpByTheTextsAlignment() {
        let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(1)) {
            Text("abcd\nab").multilineTextAlignment(.center).lineSpacing(10)
        }
        // 40 wide and 20 + 10 + 20 = 50 high, from (480, 225); both lines centred across it.
        #expect(texts(scene).map(\.center) == [Point(x: 500, y: 235), Point(x: 500, y: 265)])
    }

    @Test func paddingOffersWhatItHoldsTheRoomInsideIt() {
        let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(1)) {
            Text("aa bb cc").padding(5).frame(width: 60).background(Rectangle())
        }
        // The text is offered 60 less 10 of padding, so it wraps as at 50.
        #expect(texts(scene).map(\.string) == ["aa bb", "cc"])
        #expect(boxes(scene).map(\.size) == [Size(width: 60, height: 50)])
    }

    @Test func textTakesTheFontAroundItAndAFontOfItsOwnWins() {
        let scene = Scene(length: .seconds(1)) {
            Stack(.vertical) {
                Text("a")
                Text("b").font(.system(size: 30))
            }
            .font(.system(size: 20, weight: .bold))
            Text("c")
        }
        #expect(texts(scene).map(\.font) == [.system(size: 20, weight: .bold), .system(size: 30), .system(size: 17)])
    }

    @Test func theClosestFontWinsAndAWeightChangesOnlyTheWeight() {
        let scene = Scene(length: .seconds(1)) {
            Group { Text("a") }.font(.system(size: 10)).font(.system(size: 30))
            Group { Text("b") }.font(.system(size: 20)).fontWeight(.bold)
        }
        #expect(texts(scene).map(\.font) == [.system(size: 10), .system(size: 20, weight: .bold)])
    }

    @Test func aBoxFillsTheFrameItsIn() {
        let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(1)) {
            Rectangle().frame(width: 30, height: 20)
        }
        #expect(boxes(scene).map(\.size) == [Size(width: 30, height: 20)])
    }

    struct Chip: Element {
        let word: String
        var body: some Element { Text(word).padding(5) }
    }

    @Test func aPartIsKnownByItsTypeAndPlace() {
        let scene = Scene(length: .seconds(1)) {
            Chip(word: "a")
            Chip(word: "b")
        }
        // Padding makes the text a group: what it is sits inside it, and each line inside that.
        #expect(
            texts(scene).map(\.identity.description) == [
                "part-0 › shape-0 › content › line-0", "part-1 › shape-0 › content › line-0",
            ])
    }

    struct Badge: Element {
        var body: some Element { Text("b").padding(5) }
    }

    @Test func partsOfDifferentTypesInTheSamePlaceAreDifferentParts() {
        let chip = texts(Scene(length: .seconds(1)) { Chip(word: "b") }).first?.identity
        let badge = texts(Scene(length: .seconds(1)) { Badge() }).first?.identity
        #expect(chip?.description == badge?.description)
        #expect(chip != badge)
        #expect(chip == texts(Scene(length: .seconds(1)) { Chip(word: "c") }).first?.identity)
    }

    @Test func aRadiusNeverPassesHalfTheShorterSide() {
        let scene = Scene(length: .seconds(1)) { RoundedRectangle(cornerRadius: 50).size(Size(width: 100, height: 20)) }
        #expect(boxes(scene).first?.radius == 10)
    }
}

struct ImageTests {
    /// The start of a PNG: its signature and header chunk, enough to know its size.
    static func png(width: Int, height: Int) -> [UInt8] {
        func bigEndian(_ value: Int) -> [UInt8] { [24, 16, 8, 0].map { UInt8((value >> $0) & 0xFF) } }
        return [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] + bigEndian(13) + Array("IHDR".utf8)
            + bigEndian(width) + bigEndian(height) + [8, 6, 0, 0, 0]
    }

    func image(_ element: some Element) -> Picture.Image? {
        let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(1)) {
            element.at(Point(x: 500, y: 250))
        }
        return Composition(scene, measure: CompositionTests.measure).picture(at: .start).items.all.compactMap {
            if case .picture(let image) = $0.paint { image } else { nil }
        }.first
    }

    @Test func anAssetKnowsItsSizeFromItsHeader() throws {
        let asset = try ImageAsset(name: "photo", bytes: Self.png(width: 400, height: 200))
        #expect(asset.format == .png)
        #expect(asset.pixels.width == 400 && asset.pixels.height == 200)
    }

    @Test func webPsKnowTheirSizeInEachOfTheirKinds() throws {
        func riff(_ chunk: String, _ data: [UInt8]) -> [UInt8] {
            Array("RIFF".utf8) + [0, 0, 0, 0] + Array("WEBP".utf8) + Array(chunk.utf8) + [0, 0, 0, 0] + data
        }
        // Lossy: a frame tag, the start code, then 14 bits each, little-endian.
        let lossy = riff("VP8 ", [0, 0, 0, 0x9D, 0x01, 0x2A, 0x80, 0x02, 0x68, 0x01])
        // Lossless: a signature, then width and height less one, 14 bits each, packed.
        let packed = (640 - 1) | ((360 - 1) << 14)
        let lossless = riff("VP8L", [0x2F] + [0, 8, 16, 24].map { UInt8((packed >> $0) & 0xFF) })
        // Extended: flags, then the canvas less one, 24 bits each.
        let extended = riff("VP8X", [0, 0, 0, 0, 0x7F, 0x02, 0x00, 0x67, 0x01, 0x00])
        for bytes in [lossy, lossless, extended] {
            let asset = try ImageAsset(name: "steppe", bytes: bytes)
            #expect(asset.format == .webP)
            #expect(asset.pixels.width == 640 && asset.pixels.height == 360)
        }
    }

    @Test func anAVIFKnowsItsSizeFromItsPrimaryItemsExtent() throws {
        func box(_ type: String, _ content: [UInt8]) -> [UInt8] {
            let size = 8 + content.count
            return [24, 16, 8, 0].map { UInt8((size >> $0) & 0xFF) } + Array(type.utf8) + content
        }
        func word(_ value: Int) -> [UInt8] { [24, 16, 8, 0].map { UInt8((value >> $0) & 0xFF) } }
        let full: [UInt8] = [0, 0, 0, 0]
        // Two extents: a thumbnail's first, then the primary item's, which is item 2.
        let ipco = box("ipco", box("ispe", full + word(64) + word(36)) + box("ispe", full + word(640) + word(360)))
        let ipma = box("ipma", full + word(2) + [0, 1, 1, 0x81] + [0, 2, 1, 0x82])
        let meta = box("meta", full + box("pitm", full + [0, 2]) + box("iprp", ipco + ipma))
        let bytes = box("ftyp", Array("avif".utf8) + [0, 0, 0, 0] + Array("mif1avif".utf8)) + meta
        let asset = try ImageAsset(name: "steppe", bytes: bytes)
        #expect(asset.format == .avif)
        #expect(asset.pixels.width == 640 && asset.pixels.height == 360)
    }

    @Test func realAVIFsReadTheirSize() throws {
        // The examples' own steppe pictures, from Unsplash's AVIF encoder.
        let folder = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: "Examples/Assets/Steppe")
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "avif" }
        #expect(files.count == 16)
        for file in files {
            let asset = try ImageAsset(name: "steppe", bytes: [UInt8](try Data(contentsOf: file)))
            #expect(asset.format == .avif && asset.pixels.width == 1280 && asset.pixels.height == 720)
        }
    }

    @Test func bytesThatArentAPictureOrANameAPageCantUseMakeNoAsset() {
        let notAPicture = AssetFailure.file("photo", isNot: "a PNG, JPEG, WebP or AVIF picture")
        #expect(throws: notAPicture) { try ImageAsset(name: "photo", bytes: [1, 2, 3]) }
        #expect(notAPicture.description == "photo isn't a PNG, JPEG, WebP or AVIF picture")
        #expect(throws: AssetFailure.name("a photo", allowed: "letters, digits, - and _")) {
            try ImageAsset(name: "a photo", bytes: Self.png(width: 1, height: 1))
        }
    }

    @Test func anImageIsDrawnAPointAPixel() throws {
        let asset = try ImageAsset(name: "photo", bytes: Self.png(width: 400, height: 200))
        #expect(image(Image(asset))?.size == Size(width: 400, height: 200))
    }

    @Test func anImageFitsOrFillsItsSizeInTheMiddle() throws {
        let asset = try ImageAsset(name: "photo", bytes: Self.png(width: 400, height: 200))
        #expect(image(Image(asset).size(Size(width: 100, height: 100)))?.size == Size(width: 100, height: 50))
        #expect(
            image(Image(asset).size(Size(width: 100, height: 100), contentMode: .fill))?.size
                == Size(width: 200, height: 100))
        #expect(image(Image(asset).size(Size(width: 100, height: 100)))?.center == Point(x: 500, y: 250))
    }

    static func items(_ element: some Element, at moment: Moment = .start) -> [Picture.Item] {
        let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(2)) {
            element.at(Point(x: 500, y: 250))
        }
        return Composition(scene, measure: CompositionTests.measure).picture(at: moment).items.all
    }

    /// As a path does: a picture in a frame fills it, fitted inside.
    @Test func anImageFillsItsFrame() throws {
        let asset = try ImageAsset(name: "photo", bytes: Self.png(width: 400, height: 200))
        #expect(image(Image(asset).frame(width: 100, height: 100))?.size == Size(width: 100, height: 50))
    }

    /// Any shape is painted with a picture, which covers it unless it's to fit; round, it's cut, and whole, it isn't.
    @Test func anyShapeIsPaintedWithAPicture() throws {
        let asset = try ImageAsset(name: "photo", bytes: Self.png(width: 400, height: 200))
        let side = Size(width: 100, height: 100)
        #expect(image(Circle().fill(asset).size(side))?.size == Size(width: 200, height: 100))
        #expect(image(Circle().fill(asset, contentMode: .fit).size(side))?.size == Size(width: 100, height: 50))
        func isWhole(_ element: some Element) -> Bool? {
            Self.items(element).compactMap {
                if case .rectangle(let rectangle) = $0 { rectangle.whole != nil } else { nil }
            }.first
        }
        #expect(isWhole(Image(asset)) == true && isWhole(Image(asset).size(side)) == true)
        #expect(isWhole(Image(asset).size(side, contentMode: .fill)) == false)
        #expect(isWhole(Circle().fill(asset).size(side)) == false)
        // An edge reaches half its width past the frame, and the picture covers all of it.
        #expect(image(Circle().stroke(asset, width: 20).size(side))?.size == Size(width: 240, height: 120))
    }

    /// A stroke goes over what a shape's painted with, and trims alone; on a shape not painted yet, it's all there is.
    @Test func aStrokeGoesOverAFill() throws {
        let asset = try ImageAsset(name: "photo", bytes: Self.png(width: 400, height: 200))
        let bordered = Self.items(Image(asset).stroke(.white, width: 4).trim(to: 0.5))
        #expect(bordered.count == 2 && Set(bordered.map(\.identity)).count == 2)
        guard case .rectangle(let photo) = bordered.first, case .path(let edge) = bordered.last else {
            Issue.record("not a photo and part of its edge")
            return
        }
        #expect(photo.whole != nil && edge.paint == .color(.white) && edge.stroke?.to == 0.5)
        #expect(Self.items(Rectangle().size(Size(width: 10, height: 10)).stroke(.white)).count == 1)
        #expect(Self.items(Circle().size(Size(width: 10, height: 10)).fill(.black).stroke(.white)).count == 2)
    }

    /// In SVG a picture that's whole is drawn as it is, one filling a shape is cut to it, and an edge's is a pattern.
    @Test func svgPaintsWithAPicture() throws {
        let asset = try ImageAsset(name: "photo", bytes: Self.png(width: 400, height: 200))
        func svg(_ element: some Element) -> String {
            SVGRenderer.drawing(
                of: Composition(
                    Scene(size: Size(width: 1000, height: 500), length: .seconds(1)) { element },
                    measure: CompositionTests.measure))
        }
        let side = Size(width: 100, height: 100)
        let whole = svg(Image(asset))
        #expect(!whole.contains("<pattern") && !whole.contains("<clipPath"))
        #expect(svg(Circle().fill(asset).size(side)).contains("clip-path=\"url(#blink-picture"))
        #expect(svg(Circle().stroke(asset, width: 8).size(side)).contains("stroke=\"url(#blink-picture"))
    }
}

struct VideoTests {
    static func clip() throws -> VideoAsset { try VideoAsset(name: "demo", bytes: file()) }
    static func file() throws -> [UInt8] {
        let file = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: "Examples/Assets/Clips/demo.mp4")
        return [UInt8](try Data(contentsOf: file))
    }

    /// A video keeps its sound whatever's drawn over it; as a paint it's only a picture.
    @Test func aBorderedVideoStillSounds() throws {
        let clip = try Self.clip()
        func sounds(_ element: some Element) -> Int {
            let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(1)) { element }
            return Composition(scene, measure: CompositionTests.measure).sounds.count
        }
        #expect(sounds(Video(clip).stroke(.white, width: 4).trim(to: 0.5)) == 1)
        #expect(sounds(Circle().fill(clip)) == 0)
    }

    @Test func aClipKnowsItsSizeLengthAndSoundFromItsHeader() throws {
        let clip = try Self.clip()
        #expect(clip.container == .mp4)
        #expect(clip.pixels.width == 960 && clip.pixels.height == 540)
        #expect(abs(clip.length.seconds - 6) < 0.05)
        #expect(clip.hasSound)
    }

    @Test func picturesInTheSameBoxesArentVideos() throws {
        let folder = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: "Examples/Assets/Steppe/01.avif")
        let bytes = [UInt8](try Data(contentsOf: folder))
        #expect(throws: AssetFailure.file("steppe", isNot: "an MP4 or QuickTime video")) {
            try VideoAsset(name: "steppe", bytes: bytes)
        }
    }

    @Test func aClipPlaysFromItsStartAtItsOwnSpeedAndHoldsItsLastFrame() throws {
        let clip = try Self.clip()
        #expect(try Self.showing(at: .seconds(2)) { Video(clip) } == .seconds(2))
        #expect(try Self.showing(at: .seconds(9)) { Video(clip) } == .start + clip.length)
        // Before its time starts, in a time that runs back to before it, its first frame.
        let back = Track(Moment.start).linear(to: .start - .seconds(1), over: .seconds(1))
        #expect(try Self.showing(at: .seconds(1)) { Video(clip).currentTime(back) } == .start)
    }

    /// The moment of its clip a video in a scene shows at a moment of the scene.
    static func showing(at moment: Moment, @ElementBuilder _ elements: () -> Elements) throws -> Moment {
        let scene = Scene(size: Size(width: 400, height: 200), length: .seconds(12), elements)
        let items = Composition(scene, measure: CompositionTests.measure).picture(at: moment).items.all
        let video = items.compactMap { $0.video }.first
        return try #require(video?.moment)
    }

    @Test func aClipCanPlayFasterAndRoundAndRound() throws {
        let clip = try Self.clip()
        // Starting again each time it ends, then twice as fast: 4 s in is 8 s of a 6 s clip, 2 s into it the
        // second time round.
        let shows = try Self.showing(at: .seconds(4)) { Video(clip).loop(every: clip.length).playbackRate(2) }
        #expect(shows == Moment(sinceStart: .seconds(8) - clip.length.duration))
    }

    @Test func aTrackCanFreezeAClip() throws {
        let clip = try Self.clip()
        let course = Track(Moment.start).linear(to: .seconds(2), over: .seconds(2)).hold(for: .seconds(1))
        #expect(try Self.showing(at: .milliseconds(2500)) { Video(clip).currentTime(course) } == .seconds(2))
    }

    @Test func aVideosSoundFollowsTheRunItsIn() throws {
        let clip = try Self.clip()
        let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(10)) {
            Run(from: .seconds(3), end: .after(.seconds(4))) { Video(clip).volume(0.5) }
        }
        let sound = try #require(Composition(scene, measure: CompositionTests.measure).sounds.first)
        #expect(sound.playing(at: .seconds(2)) == nil)
        #expect(sound.playing(at: .seconds(4))?.moment.seconds == 1)
        #expect(sound.playing(at: .seconds(4))?.volume == 0.5)
        #expect(sound.playing(at: .seconds(8)) == nil)
    }

    @Test func aMutedVideoHasNoSound() throws {
        let clip = try Self.clip()
        let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(1)) { Video(clip).muted() }
        #expect(Composition(scene, measure: CompositionTests.measure).sounds.isEmpty)
    }
}

struct TimingTests {
    /// A box that moves 100 points a second for four seconds.
    static var mover: some Element {
        Rectangle().size(Size(width: 10, height: 10))
            .at(Track(Point(x: 0, y: 50)).linear(to: Point(x: 400, y: 50), over: .seconds(4)))
    }

    static func boxes(_ scene: Scene, at moment: Moment) -> [Picture.Rectangle] {
        Composition(scene, measure: CompositionTests.measure).picture(at: moment).everyItem.compactMap {
            if case .rectangle(let rectangle) = $0 { rectangle } else { nil }
        }
    }

    static func scene(@ElementBuilder _ elements: () -> Elements) -> Scene {
        Scene(size: Size(width: 400, height: 100), length: .seconds(8), elements)
    }

    @Test func aWindowReadsItsOwnTimeFromItsHolders() {
        let half = Run.Window(start: .seconds(1), end: .withHolder, pace: .rate(0.5))
        #expect(
            half.moment(at: .milliseconds(500)) == nil && half.moment(at: .seconds(3)) == .seconds(1) && !half.isShift)
        #expect(Run.Window(start: .seconds(1), end: .withHolder).isShift)
        // Held from one to two seconds in, then back to its start.
        let course = Run.Window(
            start: .seconds(0), end: .withHolder,
            pace: .course(
                .track(
                    Track(Moment.start).linear(to: .seconds(1), over: .seconds(1)).hold(for: .seconds(1)).linear(
                        to: .seconds(0), over: .seconds(1)))))
        #expect(
            course.moment(at: .milliseconds(500)) == .milliseconds(500)
                && course.moment(at: .milliseconds(1500)) == .seconds(1)
                && course.moment(at: .milliseconds(2500)) == .milliseconds(500))
        let round = Run.Window(start: .seconds(0), end: .withHolder, loop: .seconds(2))
        #expect(
            round.moment(at: .milliseconds(1500)) == .milliseconds(1500)
                && round.moment(at: .milliseconds(2500)) == .milliseconds(500)
                && round.moment(at: .seconds(4)) == .start)
    }

    @Test func whatIsInAnElementMovesAtItsPlaybackRate() {
        let scene = Self.scene { Self.mover.playbackRate(0.5) }
        #expect(Self.boxes(scene, at: .seconds(2)).first?.center.x == 100)
        #expect(Self.boxes(scene, at: .seconds(6)).first?.center.x == 300)
    }

    @Test func whatIsInAnElementFollowsItsCurrentTimeHeldAndBack() {
        let scene = Self.scene {
            Self.mover.currentTime(
                Track(Moment.start).linear(to: .seconds(2), over: .seconds(2)).hold(for: .seconds(2)).linear(
                    to: .seconds(1), over: .seconds(1)))
        }
        #expect(Self.boxes(scene, at: .seconds(1)).first?.center.x == 100)
        // Held at its second second from two to four, then run back.
        #expect(Self.boxes(scene, at: .seconds(3)).first?.center.x == 200)
        #expect(Self.boxes(scene, at: .milliseconds(4500)).first?.center.x == 150)
    }

    @Test func whatIsInAnElementStartsAgainEveryLoop() {
        let scene = Self.scene { Self.mover.loop(every: .seconds(2)) }
        #expect(
            Self.boxes(scene, at: .seconds(1)).first?.center.x == 100
                && Self.boxes(scene, at: .seconds(3)).first?.center.x == 100)
    }

    @Test func timesInsideOneAnotherAreReadGoingDown() {
        // Twice as fast, inside a run that starts a second in: where the same run has it a second later.
        let fast = Self.scene { Run(from: .seconds(1)) { Self.mover.playbackRate(2) } }
        let plain = Self.scene { Run(from: .seconds(1)) { Self.mover } }
        #expect(Self.boxes(fast, at: .milliseconds(500)).isEmpty)
        #expect(Self.boxes(fast, at: .seconds(2)).first?.center == Self.boxes(plain, at: .seconds(3)).first?.center)
        #expect(Self.boxes(fast, at: .seconds(2)).first?.center != Self.boxes(plain, at: .seconds(2)).first?.center)
    }

    @Test func whatFollowsSomethingInAHeldTimeFindsItWhereItIsHeld() {
        // A marker outside follows a box whose time is held at its second second: it stays over it.
        let scene = Self.scene {
            Self.mover.named("mover").currentTime(
                Track(Moment.start).linear(to: .seconds(2), over: .seconds(2)).hold(for: .seconds(4)))
            Rectangle().size(Size(width: 4, height: 4)).at(.place(of: "mover", at: .center)).named("marker")
        }
        for moment: Moment in [.seconds(1), .seconds(3), .seconds(5)] {
            let boxes = Self.boxes(scene, at: moment)
            #expect(boxes.count == 2 && boxes[0].center == boxes[1].center)
        }
        #expect(Self.boxes(scene, at: .seconds(5)).first?.center.x == 200)
    }

    @Test func aClipInARetimedElementPlaysAtItsTimeAndSoDoesItsSound() throws {
        let clip = try VideoTests.clip()
        let scene = Scene(size: Size(width: 400, height: 200), length: .seconds(6)) { Video(clip).playbackRate(0.5) }
        let composition = Composition(scene, measure: CompositionTests.measure)
        let video = composition.picture(at: .seconds(2)).videos.first
        #expect(video?.moment.seconds == 1)
        let stretches = try #require(composition.sounds.first).stretches(in: scene)
        #expect(stretches.count == 1 && abs((stretches.first?.rate ?? 0) - 0.5) < 0.000_1)
    }
}

struct FilterTests {
    /// An effect made of Blink's own, as a part is made of elements.
    struct Glow: Effect {
        let color: Color
        var body: some Effect {
            Blur(radius: 2)
            Shadow(color: color, radius: 24)
        }
    }

    static func filtered(_ items: [Picture.Item]) -> [Picture.Filtered] {
        items.flatMap { item -> [Picture.Filtered] in
            if case .filtered(let filtered) = item { [filtered] + Self.filtered(filtered.items.all) } else { [] }
        }
    }

    @Test func anElementsFiltersApplyInTheOrderGivenTheLastOutermost() {
        let scene = Scene(size: Size(width: 400, height: 200), length: .seconds(1)) {
            Rectangle().size(Size(width: 40, height: 40)).blur(radius: 3).shadow(color: .white, radius: 8, x: 2, y: 4)
        }
        let found = Self.filtered(Composition(scene, measure: CompositionTests.measure).picture(at: .start).items.all)
        #expect(
            found.map(\.filter) == [
                .shadow(color: .white, radius: 8, offset: Point(x: 2, y: 4)), .blur(radius: 3),
            ])
        // The blurred box is what the shadow is of.
        #expect(found.first?.items.all.count == 1 && found.last?.items.all.count == 1)
        if case .rectangle? = found.last?.items.all.first {} else { Issue.record("the blur holds the box") }
    }

    @Test func anEffectYouMakeIsItsBodysFilters() {
        let scene = Scene(size: Size(width: 400, height: 200), length: .seconds(1)) {
            Text("a").effect(Glow(color: .white))
        }
        let found = Self.filtered(Composition(scene, measure: CompositionTests.measure).picture(at: .start).items.all)
        #expect(found.map(\.filter) == [.shadow(color: .white, radius: 24, offset: .zero), .blur(radius: 2)])
    }

    @Test func aFiltersRadiusFollowsItsTrackAndTheElementsScale() {
        let scene = Scene(size: Size(width: 400, height: 200), length: .seconds(2)) {
            Rectangle().size(Size(width: 40, height: 40)).blur(
                radius: Track<Distance>(0).linear(to: 10, over: .seconds(2))
            )
            .scale(2)
        }
        let composition = Composition(scene, measure: CompositionTests.measure)
        #expect(Self.filtered(composition.picture(at: .seconds(1)).items.all).map(\.filter) == [.blur(radius: 10)])
    }

    @Test func aFilterGivenAfterAPlacementIsOnTheElementWhereItIs() throws {
        // A filter is on the element's finished picture: given after a placement, it doesn't move the element.
        let scene = Scene(size: Size(width: 400, height: 200), length: .seconds(1)) {
            Rectangle().size(Size(width: 40, height: 40)).at(Point(x: 100, y: 50)).blur(radius: 4)
        }
        let found = Self.filtered(Composition(scene, measure: CompositionTests.measure).picture(at: .start).items.all)
        #expect(found.count == 1)
        if case .rectangle(let rectangle)? = found.first?.items.all.first {
            #expect(rectangle.center == Point(x: 100, y: 50))
        }
    }
}

struct StretchesTests {
    @Test func aSoundIsHeardWhereItsClipMovesForward() throws {
        let clip = try VideoTests.clip()
        // Plays, holds a second, runs back, plays on at twice the speed.
        let scene = Scene(size: Size(width: 400, height: 200), length: .seconds(6)) {
            // Its volume is given after its time, so it's on the scene's: it fades over the scene's last second.
            Video(clip)
                .currentTime(
                    Track(Moment.start).linear(to: .seconds(2), over: .seconds(2)).hold(for: .seconds(1))
                        .linear(to: .seconds(1), over: .seconds(1)).linear(to: .seconds(5), over: .seconds(2))
                )
                .volume(Track(1).hold(for: .seconds(5)).linear(to: 0, over: .seconds(1)))
        }
        let sound = try #require(Composition(scene, measure: CompositionTests.measure).sounds.first)
        let stretches = sound.stretches(in: scene)
        #expect(stretches.count == 2)
        #expect(stretches[0].scene == 0...2 && stretches[0].clip == 0...2 && abs(stretches[0].rate - 1) < 0.000_1)
        #expect(abs(stretches[1].scene.lowerBound - 4) < 0.000_1 && abs(stretches[1].scene.upperBound - 6) < 0.000_1)
        #expect(abs(stretches[1].clip.lowerBound - 1) < 0.000_1 && abs(stretches[1].rate - 2) < 0.000_1)
        // Only as much as the clip's sound has.
        #expect(stretches[1].within(0...3)?.scene.upperBound == stretches[1].scene.lowerBound + 1)
        let volumes = sound.volumes(in: scene)
        #expect(volumes.count == scene.frames.count + 1 && volumes.first == .full && volumes.last == .silent)
    }
}

struct VideoSamplesTests {
    /// The example clip: H.264 with frames stored out of the order they show in, as ffprobe reads it.
    static func picture() throws -> VideoAsset.Samples {
        let clip = try VideoTests.clip()
        guard case .file(let bytes) = clip.source else { throw CancellationError() }
        return try #require(VideoAsset.Samples(bytes))
    }

    @Test func aClipUnpacksIntoItsSamples() throws {
        let picture = try Self.picture()
        #expect(picture.codec.name == "avc1.640020")
        #expect(picture.coded.width == 960 && picture.coded.height == 540)
        #expect(picture.samples.count == 360)
        let first = picture.samples[0]
        #expect(first.bytes == 7867..<9297 && first.time == .start && first.isSync)
        // The second stored shows fifth: frames between them are stored after it.
        #expect(abs(picture.samples[1].time.seconds - 4.0 / 60) < 0.000_001 && !picture.samples[1].isSync)
    }

    @Test func aMomentFindsTheSampleShowingAndWhereDecodingStarts() throws {
        let picture = try Self.picture()
        // The frame showing a little after 2/60 is the third stored.
        #expect(picture.index(at: Moment(sinceStart: .seconds(2.5 / 60))) == 2)
        #expect(picture.index(at: .start) == 0)
        // A hair short of the frame at 23/60, as sixtieths added up are, is that frame.
        let short = stride(from: 0.0, to: 0.39, by: 1.0 / 60).map { $0 }[23]
        #expect(
            short < 23.0 / 60
                && picture.samples[picture.index(at: Moment(sinceStart: .seconds(short)))].time
                    == Moment(sinceStart: .seconds(23) / 60)
        )
        let last = picture.index(at: .seconds(100))
        #expect(picture.samples.allSatisfy { $0.time <= picture.samples[last].time })
        let start = picture.syncIndex(for: last)
        #expect(picture.samples[start].isSync && !picture.samples[(start + 1)...last].contains { $0.isSync })
        #expect(picture.syncIndex(for: 0) == 0)
    }
}

struct TypefaceTests {
    @Test func aTypefaceIsItsFileOrItsAddress() throws {
        let file = try Typeface(name: "Mine", bytes: [0x00, 0x01, 0x00, 0x00, 0x00])
        #expect(file.source == .file(.trueType, bytes: [0x00, 0x01, 0x00, 0x00, 0x00]))
        let url = try #require(URL(string: "/fonts/mine.woff2?v=2"))
        #expect(try Typeface(name: "Mine", url: url).source == .url(url))
        #expect(throws: AssetFailure.file("Mine", isNot: "a TrueType or OpenType font")) {
            try Typeface(name: "Mine", bytes: [1, 2, 3, 4, 5])
        }
    }

    @Test func anAssetByAddressCarriesWhatItsFileSays() throws {
        let file = try VideoTests.clip()
        let (clips, sky) = (try #require(URL(string: "/clips/demo.mp4")), try #require(URL(string: "sky.avif")))
        let clip = try VideoAsset(
            name: "demo", url: clips, container: file.container, pixels: file.pixels, length: file.length,
            hasSound: file.hasSound)
        #expect(clip.pixels == file.pixels && clip.length == file.length && clip.source == .url(clips))
        let picture = try ImageAsset(name: "sky", url: sky, format: .avif, pixels: (1280, 720))
        let scene = Scene(size: Size(width: 400, height: 200), length: .seconds(1)) { Image(picture) }
        #expect(Composition(scene, measure: CompositionTests.measure).images == [picture])
        #expect(throws: AssetFailure.noPixels("sky")) {
            try ImageAsset(name: "sky", url: sky, format: .avif, pixels: (0, 720))
        }
    }

    @Test func aCompositionKnowsItsTypefaces() throws {
        let url = try #require(URL(string: "/fonts/mine.woff2"))
        let mine = try Typeface(name: "Mine", url: url)
        let scene = Scene(size: Size(width: 400, height: 200), length: .seconds(1)) {
            Stack(.vertical) {
                Text("a").font(.custom(mine, size: 20))
                Text("b").font(.custom(mine, size: 30))
                Text("c")
            }
        }
        #expect(Composition(scene, measure: CompositionTests.measure).typefaces == [mine])
    }
}

struct RecordedMeasureTests {
    @Test func aRecordedMeasureLaysTextOutAsTheOneItRecorded() {
        let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(1)) {
            Text("ab cd ef").frame(width: 50)
            Text("ab cd ef")
        }
        let record = Measure.Record()
        let measured = Composition(scene, measure: CompositionTests.measure.recording(into: record))
        let replayed = Composition(scene, measure: .replaying(record.answers))
        func texts(_ composition: Composition) -> [Picture.Text] {
            composition.picture(at: .start).items.all.compactMap { if case .text(let text) = $0 { text } else { nil } }
        }
        #expect(texts(replayed) == texts(measured))
        // The same words at two widths are two questions.
        #expect(record.answers.count == 2)
    }

    @Test func aTextsBaselineComesWithItsPicture() {
        let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(1)) { Text("ab") }
        let text = Composition(scene, measure: CompositionTests.measure).picture(at: .start).items.all.compactMap {
            if case .text(let text) = $0 { text } else { nil }
        }.first
        #expect(text?.baseline == 15)
    }
}

struct CameraTests {
    func picture(_ scene: Scene, at moment: Moment = .start) -> [Picture.Item] {
        Composition(scene, measure: CompositionTests.measure).picture(at: moment).items.all
    }
    func boxes(_ items: [Picture.Item]) -> [Picture.Rectangle] {
        items.flatMap { item -> [Picture.Rectangle] in
            switch item {
            case .rectangle(let rectangle): [rectangle]
            case .masked(let masked): boxes(masked.items.all)
            default: []
            }
        }
    }

    @Test func aCharacterIsAPlace() {
        // "abc" is 30 wide around 500: its second character spans 495...505, its line 240...260.
        let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(1)) {
            Text("abc").at(Point(x: 500, y: 250)).named("word")
            Rectangle().size(Size(width: 2, height: 2)).at(.place(of: "word", character: 1, at: .top))
        }
        #expect(boxes(picture(scene)).first?.center == Point(x: 500, y: 240))
    }

    @Test func aCameraPutsItsPointInTheMiddleAndScalesAroundIt() {
        let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(1)) {
            Camera(zoom: Scale(2), on: .place(of: "seen")) {
                Rectangle().size(Size(width: 10, height: 10)).at(Point(x: 100, y: 100)).named("seen")
                Rectangle().size(Size(width: 10, height: 10)).at(Point(x: 110, y: 100))
            }
        }
        let seen = boxes(picture(scene))
        #expect(seen.map(\.center) == [Point(x: 500, y: 250), Point(x: 520, y: 250)])
        #expect(seen.first?.size == Size(width: 20, height: 20))
    }

    @Test func aCameraOnItsMiddleAtAZoomOfOneShowsWhatItHoldsAsLaidOut() {
        let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(1)) {
            Camera(zoom: Scale(1), on: .inLayout) {
                Rectangle().size(Size(width: 10, height: 10)).at(Point(x: 100, y: 100))
            }
        }
        #expect(boxes(picture(scene)).first?.center == Point(x: 100, y: 100))
    }

    @Test func aCameraGlidesFromOnePlaceToAnother() {
        let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(2)) {
            Camera(zoom: Scale(1), on: Track(Placement.place(of: "a")).linear(to: .place(of: "b"), over: .seconds(2))) {
                Rectangle().size(Size(width: 10, height: 10)).at(Point(x: 100, y: 100)).named("a")
                Rectangle().size(Size(width: 10, height: 10)).at(Point(x: 300, y: 100)).named("b")
            }
        }
        // Halfway, it's on the point between them: 200, 100 comes to the middle.
        #expect(boxes(picture(scene, at: .seconds(1))).first?.center == Point(x: 400, y: 250))
    }

    /// Zooming in on a place, or out from one, the place crosses the picture straight between where it's seen and the
    /// middle, never swinging out on the way.
    @Test func aCameraZoomingToAPlaceBringsItStraightToTheMiddle() {
        func seen(from zoom: Scale, to end: Scale, _ from: Placement, _ to: Placement, at seconds: Double) -> Point? {
            let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(2)) {
                Camera(
                    zoom: Track(zoom).slowIn(to: end, over: .seconds(1)),
                    on: Track(from).slowIn(to: to, over: .seconds(1))
                ) {
                    Rectangle().size(Size(width: 10, height: 10)).at(Point(x: 100, y: 150)).named("place")
                }
            }
            return boxes(picture(scene, at: .seconds(seconds))).first?.center
        }
        for step in 0...20 {
            let share = Double(step) / 20
            let progress = Curve.slowIn.progress(share)
            let zooming = seen(from: 1, to: 40, .inLayout, .place(of: "place"), at: share)
            let leaving = seen(from: 40, to: 1, .place(of: "place"), .inLayout, at: share)
            for (point, left) in [(zooming, 1 - progress), (leaving, progress)] {
                #expect(abs((point?.x ?? 0) - (500 - 400 * left)) < 1e-6)
                #expect(abs((point?.y ?? 0) - (250 - 100 * left)) < 1e-6)
            }
        }
    }
}

struct MaskTests {
    func masked(_ element: some Element) -> Picture.Masked? {
        let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(1)) {
            element.at(Point(x: 500, y: 250))
        }
        return Composition(scene, measure: CompositionTests.measure).picture(at: .start).items.all.compactMap {
            if case .masked(let masked) = $0 { masked } else { nil }
        }.first
    }

    @Test func aClippedElementShowsThroughABoxFillingItsFrame() {
        let clipped = masked(Rectangle().size(Size(width: 100, height: 50)).clipped())
        guard case .rectangle(let mask) = clipped?.mask.all.first,
            case .rectangle(let rectangle) = clipped?.items.all.first
        else {
            Issue.record("not a box through a box")
            return
        }
        #expect(mask.center == rectangle.center && mask.size == rectangle.size)
    }

    @Test func aMasksElementsAreLaidOutInTheFramesMiddleAndMove() {
        let wipe = masked(
            Rectangle().size(Size(width: 200, height: 100))
                .mask { Rectangle().size(Size(width: 50, height: 100)).at(Track(Point(x: 25, y: 50))) })
        guard case .rectangle(let mask) = wipe?.mask.all.first else {
            Issue.record("no mask")
            return
        }
        // At the frame's left: the frame spans 400...600.
        #expect(mask.center == Point(x: 425, y: 250))
    }

    @Test func aMaskDoesntTakeTheOpacityOfWhatItsOver() {
        let faded = masked(Rectangle().size(Size(width: 100, height: 100)).clipped().opacity(0.5))
        guard case .rectangle(let mask) = faded?.mask.all.first, case .rectangle(let rectangle) = faded?.items.all.first
        else {
            Issue.record("not a box through a box")
            return
        }
        #expect(mask.opacity == 1 && rectangle.opacity == 0.5)
    }
}

struct PathTests {
    func shape(_ path: some Element) -> Picture.PaintedPath? {
        let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(2)) { path.at(Point(x: 500, y: 250)) }
        return Composition(scene, measure: CompositionTests.measure).picture(at: .start).items.all.compactMap {
            if case .path(let painted) = $0 { painted } else { nil }
        }.first
    }

    @Test func pathDataReadsEveryKindOfCommand() {
        let path = Path(
            "M2 2h4v4H2zm10 0l2 2-2 2q-2 0 -2-2t2-2c1 0 2 1 2 2s-1 2-2 2a2 2 0 0 1-2-2", in: Size(width: 24, height: 24)
        )
        #expect(path.start == Point(x: 2, y: 2))
        #expect(
            path.segments.prefix(6) == [
                .line(to: Point(x: 6, y: 2)), .line(to: Point(x: 6, y: 6)), .line(to: Point(x: 2, y: 6)), .close,
                .move(to: Point(x: 12, y: 2)), .line(to: Point(x: 14, y: 4)),
            ])
        // The arc ends where the data says, as curves.
        guard case .cubic(_, _, let end) = path.segments.last else {
            Issue.record("the arc isn't curves")
            return
        }
        #expect(end == Point(x: 10, y: 4))
    }

    @Test func numbersRunTogetherAsSVGAllows() {
        #expect(Path("M.5.5L-1e1,2", in: Size(width: 1, height: 1)).segments == [.line(to: Point(x: -10, y: 2))])
    }

    @Test func aHalfCircleArcIsHalfACircleLong() {
        let path = Path("M0 10 A10 10 0 0 1 20 10", in: Size(width: 20, height: 20))
        // Half of a circle of radius 10: 10π, as near as the curves come.
        #expect(abs(Layer.Path(start: path.start, segments: path.segments).length - 10 * .pi) < 0.05)
    }

    @Test func aPathIsFittedIntoItsSizeInTheMiddle() {
        // A 10 by 10 box drawn at 40 by 20: scaled twice, 10 in from each side.
        let fitted = shape(Path("M0 0H10V10H0Z", in: Size(width: 10, height: 10)).size(Size(width: 40, height: 20)))
        #expect(fitted?.path.start == Point(x: 490, y: 240))
        #expect(fitted?.path.segments.first == .line(to: Point(x: 510, y: 240)))
    }

    /// In a frame it's fitted to the frame, as any shape fills one; with none it's as big as its view box; and given a
    /// size of its own, it's that big whatever it's in.
    @Test func aPathFillsItsFrame() {
        let square = Path("M0 0H10V10H0Z", in: Size(width: 10, height: 10))
        func width(_ element: some Element) -> Double? {
            shape(element).flatMap { painted in
                if case .line(let to) = painted.path.segments.first { to.x - painted.path.start.x } else { nil }
            }
        }
        #expect(width(square) == 10)
        #expect(width(square.frame(width: 40, height: 20)) == 20)
        #expect(width(square.fill(.white).padding(5).frame(width: 40, height: 40)) == 30)
        #expect(width(square.size(Size(width: 30, height: 30)).fill(.white).frame(width: 40, height: 40)) == 30)
        #expect(width(Stack(.horizontal) { square }) == 10)
    }

    /// Any shape's outline can be drawn on, and while it isn't all there it's a path, not a box.
    @Test func anyStrokedShapeDrawsOn() {
        let half = Circle().stroke(.white, width: 2).trim(to: 0.5).frame(width: 40, height: 40)
        #expect(shape(half)?.stroke == .init(width: 2, cap: .round, from: 0, to: 0.5))
        let whole = Circle().stroke(.white, width: 2).trim(to: 1).frame(width: 40, height: 40)
        #expect(shape(whole) == nil)
    }

    @Test func aStrokedPathDrawsOnAsFarAsItsTrim() {
        let drawn = shape(
            Path("M0 0H10", in: Size(width: 10, height: 10)).stroke(.white, width: 2).trim(from: 0.25, to: 0.75))
        #expect(drawn?.stroke == .init(width: 2, cap: .round, from: 0.25, to: 0.75))
    }
}

struct RevealTests {
    func texts(_ text: Text, at moment: Moment = .start) -> [Picture.Text] {
        let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(2)) { text.at(Point(x: 500, y: 250)) }
        return Composition(scene, measure: CompositionTests.measure).picture(at: moment).items.all.compactMap {
            if case .text(let text) = $0 { text } else { nil }
        }
    }

    @Test func wordsAreDrawnWhereTheLineSetsThem() {
        let words = texts(Text("ab cde").reveal(by: .words, 1))
        #expect(words.map(\.string) == ["ab", "cde"])
        // The line is 60 wide, around 500: "ab" spans 470...490 and "cde" 500...530.
        #expect(words.map(\.center.x) == [480, 515])
        #expect(words.map(\.size.width) == [20, 30])
    }

    @Test func eachPieceFadesInAsItsShareOfTheFractionPasses() {
        let revealed = Text("ab cd ef").reveal(by: .words, Track(0).linear(to: 1, over: .seconds(2)))
        #expect(texts(revealed).isEmpty)
        // Halfway, a word and a half of three show.
        #expect(texts(revealed, at: .seconds(1)).map(\.opacity.value) == [1, 0.5])
    }

    @Test func charactersLeaveOutTheSpaces() {
        #expect(texts(Text("a b").reveal(by: .characters, 1)).map(\.string) == ["a", "b"])
    }

    @Test func textNotRevealedIsDrawnByLine() {
        #expect(texts(Text("ab cd")).map(\.string) == ["ab cd"])
    }
}

struct GradientTests {
    @Test func aGradientsStopsComeInOrderWithTheirColoursAtTheMoment() {
        let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(1)) {
            Rectangle().size(Size(width: 100, height: 100))
                .fill(
                    .linearGradient(
                        stops: [
                            .init(Color.white, at: 1),
                            .init(Track(Color.black).linear(to: .white, over: .seconds(1)), at: 0),
                        ],
                        from: .top, to: .bottom))
        }
        let box = Composition(scene, measure: CompositionTests.measure).picture(at: .seconds(1)).items.all
            .compactMap { if case .rectangle(let rectangle) = $0 { rectangle } else { nil } }.first
        guard case .gradient(let gradient) = box?.paint else {
            Issue.record("not a gradient")
            return
        }
        #expect(gradient.stops.map(\.location) == [0, 1])
        #expect(gradient.stops.map(\.color) == [.white, .white])
        #expect(gradient.start == Point(x: 500, y: 200) && gradient.end == Point(x: 500, y: 300))
    }

    /// Any outline is filled with a gradient across its frame: a circle 60 across, in a frame 100 wide, shows only the
    /// middle of one from side to side.
    @Test func aShapesGradientGoesAcrossItsFrame() {
        let across = LinearGradient.linearGradient([.white, .black], from: .leading, to: .trailing)
        let circle = ShapeTests.rectangle(
            ShapeTests.scene { Circle().fill(across).frame(width: 100, height: 60) })
        guard case .gradient(let gradient) = circle?.paint else {
            Issue.record("not a gradient")
            return
        }
        #expect(circle?.size == Size(width: 60, height: 60))
        #expect(gradient.start == Point(x: 150, y: 100) && gradient.end == Point(x: 250, y: 100))

        let star = ShapeTests.scene { ShapeTests.star.fill(across) }
        guard case .path(let painted) = ShapeTests.drawn(star), case .gradient(let own) = painted.paint else {
            Issue.record("not a path with a gradient")
            return
        }
        #expect(own.start == Point(x: 150, y: 100) && own.end == Point(x: 250, y: 100))
        let svg = SVGRenderer.drawing(of: Composition(star, measure: CompositionTests.measure))
        #expect(svg.contains("<linearGradient") && svg.contains("fill=\"url(#"))
    }

    /// An edge takes any paint an inside does: a gradient across the frame, a rounded rectangle's as any other shape's,
    /// and across all of it however much is drawn on, so SVG gives each part of a trimmed one the same gradient.
    @Test func anEdgeTakesAGradient() {
        let across = LinearGradient.linearGradient([.white, .black], from: .leading, to: .trailing)
        let card = ShapeTests.rectangle(
            ShapeTests.scene { Rectangle().stroke(across, width: 4).frame(width: 100, height: 60) })
        guard case .gradient(let gradient) = card?.paint else {
            Issue.record("not a gradient")
            return
        }
        #expect(card?.stroke == .init(width: 4, cap: .round, from: 0, to: 1))
        #expect(gradient.start == Point(x: 150, y: 100) && gradient.end == Point(x: 250, y: 100))

        let star = ShapeTests.scene { ShapeTests.star.stroke(across, width: 4).trim(to: 0.5) }
        guard case .path(let half) = ShapeTests.drawn(star), case .gradient(let own) = half.paint else {
            Issue.record("not a path with a gradient")
            return
        }
        #expect(half.stroke == .init(width: 4, cap: .round, from: 0, to: 0.5))
        #expect(own.start == Point(x: 150, y: 100) && own.end == Point(x: 250, y: 100))
        let svg = SVGRenderer.drawing(of: Composition(star, measure: CompositionTests.measure))
        #expect(svg.components(separatedBy: "<linearGradient").count == 2 && svg.contains("stroke=\"url(#"))
    }
}

struct ElbowTests {
    func path(_ elbow: Line.Elbow, radius: Distance = .zero) -> Layer.Path? {
        let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(1)) {
            Rectangle().size(Size(width: 100, height: 50)).at(Point(x: 100, y: 100)).named("from")
            Rectangle().size(Size(width: 100, height: 50)).at(Point(x: 600, y: 400)).named("to")
            Line(from: .place(of: "from", at: .trailing), to: .place(of: "to", at: .top), elbow: elbow).radius(radius)
        }
        return Composition(scene, measure: CompositionTests.measure).picture(at: .start).items.all.compactMap {
            if case .path(let line) = $0 { line.path } else { nil }
        }.first
    }

    func ends(_ path: Layer.Path?) -> [Point] {
        path?.segments.compactMap {
            switch $0 {
            case .move(let to), .line(let to), .quadratic(_, let to), .cubic(_, _, let to): to
            case .close: nil
            }
        } ?? []
    }

    @Test func anElbowGoesAcrossThenDownToItsEnd() {
        #expect(path(.horizontalFirst)?.start == Point(x: 150, y: 100))
        #expect(ends(path(.horizontalFirst)) == [Point(x: 600, y: 100), Point(x: 600, y: 375)])
    }

    @Test func anElbowCanGoDownFirst() {
        #expect(ends(path(.verticalFirst)) == [Point(x: 150, y: 375), Point(x: 600, y: 375)])
    }

    @Test func aRoundedElbowCurvesAtItsTurn() {
        #expect(
            ends(path(.horizontalFirst, radius: 20)) == [
                Point(x: 580, y: 100), Point(x: 600, y: 120), Point(x: 600, y: 375),
            ])
    }
}

struct RotationTests {
    func boxes(_ scene: Scene) -> [Picture.Rectangle] {
        Composition(scene, measure: CompositionTests.measure).picture(at: .start).items.all.compactMap {
            if case .rectangle(let rectangle) = $0 { rectangle } else { nil }
        }
    }
    func near(_ a: Point?, _ b: Point) -> Bool {
        guard let a else { return false }
        return abs(a.x - b.x) < 0.000_001 && abs(a.y - b.y) < 0.000_001
    }

    @Test func aTurnedBoxKeepsItsPlaceAndTurnsAroundIt() {
        let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(1)) {
            Rectangle().size(Size(width: 100, height: 50)).at(Point(x: 200, y: 100)).rotation(.degrees(90))
        }
        #expect(boxes(scene).first?.rotation == .degrees(90))
        #expect(near(boxes(scene).first?.center, Point(x: 200, y: 100)))
    }

    @Test func whatALayeredStackHoldsTurnsWithIt() {
        let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(1)) {
            Stack(.layered) {
                Rectangle().size(Size(width: 100, height: 100))
                Rectangle().size(Size(width: 10, height: 10)).at(Point(x: 100, y: 50))
            }
            .at(Point(x: 500, y: 250))
            .rotation(.degrees(90))
        }
        // The small box is 50 right of the stack's middle; a quarter turn clockwise puts it 50 below.
        #expect(near(boxes(scene).last?.center, Point(x: 500, y: 300)))
        #expect(boxes(scene).last?.rotation == .degrees(90))
    }

    @Test func aLineToATurnedElementsSideFollowsTheTurn() {
        let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(1)) {
            Rectangle().size(Size(width: 100, height: 50)).at(Point(x: 500, y: 250)).rotation(.degrees(90)).named(
                "turned")
            Line(from: .point(x: 0, y: 0), to: .place(of: "turned", at: .trailing))
        }
        // Its trailing side, 50 right of its middle, turns to 50 below it.
        let line = Composition(scene, measure: CompositionTests.measure).picture(at: .start).items.all.compactMap {
            if case .path(let line) = $0 { line } else { nil }
        }.first
        guard case .line(let end) = line?.path.segments.first else {
            Issue.record("no straight line")
            return
        }
        #expect(near(end, Point(x: 500, y: 300)))
    }
}

struct LineTests {
    /// The lines in a scene, without their arrowheads, which are filled.
    func lines(_ scene: Scene, at moment: Moment = .start) -> [Picture.PaintedPath] {
        paths(scene, at: moment).filter { $0.stroke != nil }
    }
    func paths(_ scene: Scene, at moment: Moment = .start) -> [Picture.PaintedPath] {
        Composition(scene, measure: CompositionTests.measure).picture(at: moment).items.all.compactMap {
            if case .path(let path) = $0 { path } else { nil }
        }
    }
    func ends(_ line: Picture.PaintedPath) -> [Point] {
        [line.path.start]
            + line.path.segments.compactMap {
                switch $0 {
                case .move(let end), .line(let end), .quadratic(_, let end), .cubic(_, _, let end): end
                case .close: nil
                }
            }
    }

    @Test func aLineRunsBetweenTheSidesOfTheElementsItJoins() {
        let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(1)) {
            Rectangle().size(Size(width: 100, height: 50)).at(Point(x: 200, y: 100)).named("a")
            Rectangle().size(Size(width: 100, height: 50)).at(Point(x: 600, y: 100)).named("b")
            Line(from: .place(of: "a", at: .trailing), to: .place(of: "b", at: .leading))
        }
        #expect(lines(scene).map(ends) == [[Point(x: 250, y: 100), Point(x: 550, y: 100)]])
    }

    @Test func insetsAndTrimShowPartOfIt() {
        let scene = Scene(length: .seconds(1)) {
            Line(from: .point(x: 0, y: 0), to: .point(x: 100, y: 0)).inset(10).trim(to: 0.5)
        }
        // 80 of its 100 points can show; half of them does, from 10 to 50.
        let shown = lines(scene).first?.stroke
        #expect(shown?.from == 0.1)
        #expect(shown?.to == 0.5)
    }

    /// A line that's still to be drawn on isn't there at all, from either end, and is as soon as any of it shows.
    @Test func aLineTrimmedToNothingIsntThere() {
        func drawn(from: Double, to: Double) -> Int {
            lines(
                Scene(length: .seconds(1)) {
                    Line(from: .point(x: 0, y: 0), to: .point(x: 100, y: 0))
                        .trim(from: .constant(from), to: .constant(to))
                }
            ).count
        }
        #expect(drawn(from: 0, to: 0) == 0)
        #expect(drawn(from: 1, to: 1) == 0)
        #expect(drawn(from: 0, to: 0.1) == 1)
    }

    @Test func anArrowheadSitsAtTheEndOfWhatShows() {
        let scene = Scene(length: .seconds(1)) {
            Line(from: .point(x: 0, y: 0), to: .point(x: 100, y: 0)).arrow(at: .end, size: 10)
        }
        // Its tip at the end, its base 10 back, where the stroke stops.
        let heads = paths(scene).filter { $0.stroke == nil }
        #expect(heads.map(ends) == [[Point(x: 100, y: 0), Point(x: 90, y: 5), Point(x: 90, y: -5)]])
        #expect(lines(scene).first?.stroke?.to == 0.9)
    }

    /// Part of a path is the same curves cut: as long as the fraction of it says, and ending on it, across subpaths.
    @Test func aTrimmedPathIsPartOfItsCurves() throws {
        let curve = Layer.Path(
            start: .zero, segments: [.quadratic(control: Point(x: 200, y: 0), to: Point(x: 200, y: 300))])
        let part = try #require(curve.trimmed(from: 0.2, to: 0.7))
        #expect(part.segments.count == 1 && abs(part.length - curve.length / 2) < 0.5)
        let end = try #require(curve.place(at: curve.length * 0.7)?.point)
        guard case .quadratic(_, let to) = part.segments[0] else {
            Issue.record("not a curve")
            return
        }
        #expect(abs(to.x - end.x) < 0.5 && abs(to.y - end.y) < 0.5)

        let square = Layer.Path(
            start: .zero,
            segments: [
                .line(to: Point(x: 10, y: 0)), .line(to: Point(x: 10, y: 10)), .close, .move(to: Point(x: 50, y: 0)),
                .line(to: Point(x: 60, y: 0)),
            ])
        #expect(square.trimmed(from: 0, to: 1)?.length == square.length)
        #expect(square.trimmed(from: 0, to: 1)?.subpaths.count == 2)
        #expect(square.trimmed(from: 0.5, to: 0.5) == nil)
    }

    /// A line takes any paint an edge does, across all of it as it's drawn, its width too, however much of it shows: a
    /// level line 40 wide has room for a gradient from top to bottom. Its arrowhead is painted with the same.
    @Test func aLinesPaintIsAcrossAllOfItAsItsDrawn() throws {
        let down = LinearGradient.linearGradient([.white, .black], from: .top, to: .bottom)
        let level = Line(from: .point(x: 100, y: 200), to: .point(x: 300, y: 200))
        for trim in [1, 0.5] {
            let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(1)) {
                level.stroke(down, width: 40).trim(to: Animated.constant(trim)).arrow(size: 60)
            }
            let drawn = paths(scene)
            guard case .gradient(let gradient) = drawn.first?.paint else {
                Issue.record("not a gradient")
                return
            }
            #expect(gradient.start == Point(x: 200, y: 180) && gradient.end == Point(x: 200, y: 220))
            #expect(drawn.count == 2 && drawn[0].paint == drawn[1].paint)
            let svg = SVGRenderer.drawing(of: Composition(scene, measure: CompositionTests.measure))
            #expect(svg.contains("stroke=\"url(#blink-gradient") && svg.contains("fill=\"url(#blink-gradient"))
        }
        let photo = try ImageAsset(name: "photo", bytes: ImageTests.png(width: 480, height: 80))
        let painted = Scene(size: Size(width: 1000, height: 500), length: .seconds(1)) {
            level.stroke(photo, width: 40)
        }
        guard case .picture(let picture) = paths(painted).first?.paint else {
            Issue.record("not a picture")
            return
        }
        #expect(picture.center == Point(x: 200, y: 200) && picture.size == Size(width: 240, height: 40))
        // It's one of the scene's files, for an output to load.
        let composition = Composition(painted, measure: CompositionTests.measure)
        #expect(composition.images == [photo])
        #expect(SVGRenderer.drawing(of: composition).contains("stroke=\"url(#blink-picture"))
    }

    /// A canvas only as big as this would cut off what's outside it.
    @Test func whatItemsReachHoldsTheirShadowsAndEndsAtTheirMasks() throws {
        func reach(@ElementBuilder _ content: () -> Elements) throws -> Rect {
            let scene = Scene(size: Size(width: 400, height: 400), length: .seconds(1)) { content() }
            let picture = Composition(scene, measure: CompositionTests.measure).picture(at: .start)
            return try #require(Picture.reach(of: picture.items.all))
        }
        let box = Rectangle().size(Size(width: 100, height: 100)).fill(.white)
        let shadowed = try reach { box.shadow(color: .black, radius: 10, x: 0, y: 50).at(Point(x: 200, y: 200)) }
        #expect(shadowed == Rect(origin: Point(x: 120, y: 150), size: Size(width: 160, height: 180)))
        let masked = try reach {
            box.mask { Rectangle().size(Size(width: 40, height: 40)).fill(.white) }.at(Point(x: 200, y: 200))
        }
        #expect(masked == Rect(origin: Point(x: 180, y: 180), size: Size(width: 40, height: 40)))
    }

    @Test func aPlaceGivenByAFunctionIsFollowed() {
        let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(2)) {
            Rectangle().size(Size(width: 10, height: 10)).at(
                Animated<Point>.function { Point(x: 100 + 50 * $0.seconds, y: 200) })
            Group {
                Rectangle().size(Size(width: 10, height: 10)).at(
                    Animated<Placement>.function { .scene(x: 100 + 50 * $0.seconds, y: 200) })
            }
            .at(Point(x: 300, y: 300))
        }
        #expect(
            TransitionTests.boxes(scene, at: .seconds(1)).map(\.center) == [
                Point(x: 150, y: 200), Point(x: 150, y: 200),
            ])
        #expect(
            TransitionTests.boxes(scene, at: .seconds(2)).map(\.center) == [
                Point(x: 200, y: 200), Point(x: 200, y: 200),
            ])
    }

    @Test func aLineFollowsTheElementItJoins() {
        let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(2)) {
            Rectangle().size(Size(width: 10, height: 10)).at(
                Track(Point(x: 100, y: 100)).linear(to: Point(x: 300, y: 100), over: .seconds(2))
            )
            .named("moving")
            Line(from: .point(x: 0, y: 0), to: .place(of: "moving"))
        }
        #expect(lines(scene, at: .seconds(1)).map(ends) == [[Point(x: 0, y: 0), Point(x: 200, y: 100)]])
    }

    @Test func aBentLineCurvesTowardsItsControl() {
        let scene = Scene(length: .seconds(1)) {
            Line(from: .point(x: 0, y: 0), through: .point(x: 50, y: -100), to: .point(x: 100, y: 0))
        }
        guard case .quadratic(let control, let end) = lines(scene).first?.path.segments.first else {
            Issue.record("the line isn't a curve")
            return
        }
        #expect(control == Point(x: 50, y: -100))
        #expect(end == Point(x: 100, y: 0))
    }

    @Test func aCornerIsRoundedByItsRadius() {
        let scene = Scene(length: .seconds(1)) {
            Line(points: [.point(x: 0, y: 0), .point(x: 100, y: 0), .point(x: 100, y: 100)]).radius(10)
        }
        // Straight to 10 short of the corner, bent across it, then straight on.
        #expect(
            lines(scene).map(ends) == [
                [Point(x: 0, y: 0), Point(x: 90, y: 0), Point(x: 100, y: 10), Point(x: 100, y: 100)]
            ])
    }
}

struct SceneGroupTests {
    func boxes(_ scene: Scene, at moment: Moment) -> [Picture.Rectangle] {
        Composition(scene, measure: CompositionTests.measure).picture(at: moment).items.all.compactMap {
            if case .rectangle(let rectangle) = $0 { rectangle } else { nil }
        }
    }
    /// A scene with one 10-point box at a point, on a background of its own.
    func scene(_ length: Length, size: Size = Size(width: 1000, height: 500), at point: Point = Point(x: 100, y: 100))
        -> Scene
    {
        Scene(size: size, length: length, background: .white) {
            Rectangle().size(Size(width: 10, height: 10)).at(point)
        }
    }

    @Test func scenesFollowEachOtherOverlappingByTheirTransitions() {
        let group = SceneGroup(size: Size(width: 1000, height: 500)) {
            scene(.seconds(4))
            scene(.seconds(6)).transition(.opacity, over: .seconds(1))
            scene(.seconds(3))
        }
        #expect(group.scene.length == .seconds(12))
        // Each scene is its background and its box: one scene before the dissolve, two during it.
        #expect(boxes(group.scene, at: .seconds(2)).count == 2)
        #expect(boxes(group.scene, at: .milliseconds(3500)).count == 4)
        #expect(boxes(group.scene, at: .seconds(10)).count == 2)
    }

    /// `.opacity` fades the scene going out as the one coming in fades in, as SwiftUI's does; one coming in over one
    /// that stays is a transition that only comes in.
    @Test func anOpacityTransitionFadesOneSceneOutAndTheOtherIn() {
        func opacities(_ transition: Transition) -> [Opacity] {
            let group = SceneGroup(size: Size(width: 1000, height: 500)) {
                scene(.seconds(4))
                scene(.seconds(6)).transition(transition, over: .seconds(1), .linear)
            }
            return boxes(group.scene, at: .milliseconds(3500)).map(\.opacity)
        }
        #expect(opacities(.opacity) == [0.5, 0.5, 0.5, 0.5])
        #expect(opacities(.asymmetric(insertion: .opacity, removal: .identity)) == [1, 1, 0.5, 0.5])
    }

    @Test func aPushSlidesOneSceneInAndTheOtherOut() {
        let group = SceneGroup(size: Size(width: 1000, height: 500)) {
            scene(.seconds(4))
            scene(.seconds(6)).transition(.push(from: .trailing), over: .seconds(1), .linear)
        }
        // Halfway, the scene going out is half off to the left, the one coming in half on from the right.
        let centers = boxes(group.scene, at: .milliseconds(3500)).map(\.center)
        #expect(
            centers == [Point(x: 0, y: 250), Point(x: -400, y: 100), Point(x: 1000, y: 250), Point(x: 600, y: 100)])
    }

    @Test func anElementBiggerThanItsSceneDoesntMoveTheScenesPoints() {
        let group = SceneGroup(size: Size(width: 1000, height: 500)) {
            Scene(size: Size(width: 1000, height: 500), length: .seconds(1)) {
                Rectangle().size(Size(width: 3000, height: 3000))
                Rectangle().size(Size(width: 10, height: 10)).at(Point(x: 100, y: 100))
            }
        }
        #expect(boxes(group.scene, at: .milliseconds(500)).last?.center == Point(x: 100, y: 100))
    }

    @Test func aRemovalGoesToTheLookItsTransitionWouldComeInFrom() {
        // Coming in from the right while the other goes out to the left is a push.
        #expect(
            Transition.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading))
                == .push(from: .trailing))
    }

    @Test func aSceneKeepsItsOwnPointsAndASmallerOneSitsInTheMiddle() {
        let group = SceneGroup(size: Size(width: 1000, height: 500)) {
            scene(.seconds(1))
            scene(.seconds(1), size: Size(width: 100, height: 100), at: Point(x: 0, y: 0))
        }
        #expect(
            boxes(group.scene, at: .milliseconds(500)).map(\.center) == [Point(x: 500, y: 250), Point(x: 100, y: 100)])
        #expect(
            boxes(group.scene, at: .milliseconds(1500)).map(\.center) == [Point(x: 500, y: 250), Point(x: 450, y: 200)])
    }
}

struct ColorTests {
    @Test func sRGBRoundTripsThroughDisplayP3() {
        let blue = Color(sRGB: 0x2864e8)
        let back = blue.sRGB
        #expect(abs(back.red - 0x28 / 255.0) < 0.0005)
        #expect(abs(back.green - 0x64 / 255.0) < 0.0005)
        #expect(abs(back.blue - 0xe8 / 255.0) < 0.0005)
    }

    @Test func vividP3ColoursFallOutsideSRGB() {
        #expect(Color(displayP3: 1, 0, 0).sRGB.red > 1)
    }
}

struct SeedTests {
    @Test func aSeedGivesTheSameNumbersEveryTime() {
        func numbers(_ seed: Seed) -> [Double] {
            var random = seed.generator
            return (0..<5).map { _ in Double.random(in: 0...1, using: &random) }
        }
        #expect(numbers(Seed(7)) == numbers(Seed(7)))
        #expect(numbers(Seed(7)) != numbers(Seed(8)))
    }

    @Test func aSeedStartsWithTheSplitMix64Sequence() {
        // SplitMix64's published first output for seed 0, so the numbers are the algorithm's, not merely repeatable.
        var random = Seed(0).generator
        #expect(random.next() == 0xE220_A839_7B1D_CDAF)
    }
}

@Suite struct ExactTimeTests {
    @Test func timesAddUpExactly() {
        // A tenth and two tenths are three tenths, and that's frame 18 of 60 a second: none a hair apart.
        let sum = Moment.start + .milliseconds(100) + .milliseconds(200)
        #expect(sum == .milliseconds(300))
        #expect(sum == .seconds(0.3))
        #expect(sum == Moment.seconds(0.1) + .seconds(0.2))
        #expect(FrameRate.fps60.index(at: sum) == 18)
    }

    @Test func aFramesOwnMomentIsInThatFrame() {
        for rate in [FrameRate.fps24, .fps30, .fps60, .fps120] {
            let scene = Scene(rate: rate, length: .seconds(60)) {}
            #expect(scene.frames.allSatisfy { scene.frame(at: rate.moment(of: $0)) == $0 })
        }
    }

    @Test func aMomentWrittenInSecondsFallsInItsFrame() {
        // The `Double` nearest 2.8 is a hair short of it: taken as it is, it would be in frame 167.
        #expect(FrameRate.fps60.index(at: .seconds(2.8)) == 168)
    }

    @Test func aMoveEndsExactlyWhenItsTimeIsUp() {
        // Held for three tenths, then a jump: the frame at three tenths has jumped, the one before hasn't.
        let track = Track(0.0).hold(for: .milliseconds(300)).move(to: 1, over: .zero, .linear)
        #expect(track.value(at: FrameRate.fps60.moment(of: Scene(length: .seconds(1)) {}.frames[18])) == 1)
        #expect(track.value(at: FrameRate.fps60.moment(of: Scene(length: .seconds(1)) {}.frames[17])) == 0)
    }

    @Test func timeAtARateIsExact() {
        // Through windows at a rate: twice, half, a third of a time are what they are, to the attosecond below.
        func own(_ rate: Double, at holder: Moment) -> Moment? {
            Run.Window(start: .start, end: .withHolder, pace: .rate(rate)).moment(at: holder)
        }
        #expect(own(2, at: .milliseconds(300)) == .milliseconds(600))
        #expect(own(0.5, at: .seconds(7)) == .milliseconds(3500))
        #expect(
            own(0.25, at: FrameRate.fps60.moment(of: Scene(length: .seconds(1)) {}.frames[7])).map {
                $0.sinceStart == Duration.seconds(7) / 240
                    || $0.sinceStart == Duration.seconds(7) / 240 - .init(attoseconds: 1)
            } == true)
        #expect(own(1, at: .seconds(0.123456789)) == .seconds(0.123456789))
        // An instant short of four seconds, at half speed, is short of two.
        let short = Moment.seconds(4).advanced(by: .zero - Duration(attoseconds: 1))
        #expect(own(0.5, at: short).map { $0 < .seconds(2) } == true)
    }

    @Test func beforeTheStartIsAMoment() throws {
        let before = Moment.start - .seconds(1)
        #expect(before < .start && before.sinceStart == .seconds(-1))
        // A track holds what it starts with there, and a moment's frame is the first.
        #expect(Track(2.0).linear(to: 4, over: .seconds(1)).value(at: before) == 2)
        #expect(Scene(length: .seconds(1)) {}.frame(at: before).index == 0)
        // A gap between moments can be negative; a length can't.
        #expect(Length(before.since(.start)) == nil && Length(Moment.start.since(before)) == .seconds(1))
        #expect(Length.seconds(1) - .seconds(3) == .zero)
    }
}

@Suite struct AudioTests {
    /// A WAV file of silence: one channel of 16-bit samples.
    static func wav(seconds: Int, rate: Int = 48000) -> [UInt8] {
        func little(_ value: Int, _ count: Int) -> [UInt8] { (0..<count).map { UInt8(value >> (8 * $0) & 0xff) } }
        let data = seconds * rate * 2
        return Array("RIFF".utf8) + little(36 + data, 4) + Array("WAVEfmt ".utf8) + little(16, 4) + little(1, 2)
            + little(1, 2) + little(rate, 4) + little(rate * 2, 4) + little(2, 2) + little(16, 2)
            + Array("data".utf8) + little(data, 4) + [UInt8](repeating: 0, count: data)
    }
    static func asset(seconds: Int = 2) throws -> AudioAsset {
        try AudioAsset(name: "tone", bytes: wav(seconds: seconds))
    }
    static func stretches(_ scene: Scene) -> [Composition.Sound.Stretch] {
        Composition(scene, measure: CompositionTests.measure).sounds.flatMap { $0.stretches(in: scene) }
    }

    @Test func aWavFilesLengthIsReadFromItsHeader() throws {
        let asset = try Self.asset(seconds: 3)
        #expect(asset.format == .wav && asset.length == .seconds(3))
        let cut = Array(Self.wav(seconds: 1).prefix(20))
        #expect(throws: AssetFailure.file("tone", isNot: "an M4A or a WAV sound")) {
            try AudioAsset(name: "tone", bytes: cut)
        }
        #expect(throws: AssetFailure.name("not a name", allowed: "letters, digits, - and _")) {
            try AudioAsset(name: "not a name", bytes: Self.wav(seconds: 1))
        }
        #expect(throws: AssetFailure.file("noise", isNot: "an M4A or a WAV sound")) {
            try AudioAsset(name: "noise", bytes: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12])
        }
    }

    @Test func aSoundPlaysItsFileFromWhereItsTimeStarts() throws {
        let asset = try Self.asset()
        // From the scene's start, it sounds for as long as its file is, then it's silent.
        let plain = Self.stretches(Scene(length: .seconds(6)) { Audio(asset) })
        #expect(plain.count == 1 && plain.first?.scene == 0...2 && plain.first?.clip == 0...2)
        // In a run, it starts when the run does.
        let later = Self.stretches(Scene(length: .seconds(6)) { Run(from: .seconds(3)) { Audio(asset) } })
        #expect(later.count == 1 && later.first?.scene == 3...5 && later.first?.clip == 0...2)
    }

    @Test func aSoundsTimeIsWhatAnyElementsIs() throws {
        let asset = try Self.asset()
        // At half speed it takes twice as long.
        let slow = Self.stretches(Scene(length: .seconds(6)) { Audio(asset).playbackRate(0.5) })
        #expect(slow.count == 1 && slow.first?.scene == 0...4 && abs((slow.first?.rate ?? 0) - 0.5) < 0.000_1)
        // Looped, it starts again each time.
        let looped = Self.stretches(Scene(length: .seconds(6)) { Audio(asset).loop(every: asset.length) })
        #expect(looped.map(\.scene) == [0...2, 2...4, 4...6] && looped.allSatisfy { $0.clip == 0...2 })
        // Where its time is held, it's silent.
        let held = Self.stretches(
            Scene(length: .seconds(6)) {
                Audio(asset).currentTime(Track(Moment.start).linear(to: .seconds(1), over: .seconds(1)))
            })
        #expect(held.count == 1 && held.first?.scene == 0...1)
    }

    @Test func aSoundThatStartsOrStartsAgainInsideAFrameLosesNothing() throws {
        let asset = try Self.asset()
        func close(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.000_001 }
        // A third of a second isn't a whole number of frames: each time round is heard to its end, and the next
        // from its start.
        let looped = Self.stretches(Scene(length: .seconds(1)) { Audio(asset).loop(every: .milliseconds(333)) })
        #expect(looped.count == 4)
        #expect(zip(looped, [0, 0.333, 0.666, 0.999]).allSatisfy { close($0.scene.lowerBound, $1) })
        #expect(zip(looped, [0.333, 0.666, 0.999, 1]).allSatisfy { close($0.scene.upperBound, $1) })
        #expect(looped.prefix(3).allSatisfy { close($0.clip.lowerBound, 0) && close($0.clip.upperBound, 0.333) })
        // Starting between two frames, and cut between two.
        let odd = Self.stretches(
            Scene(length: .seconds(4)) {
                Run(from: .milliseconds(1005), end: .after(.milliseconds(1503))) { Audio(asset) }
            })
        #expect(odd.count == 1)
        #expect(close(odd[0].scene.lowerBound, 1.005) && close(odd[0].scene.upperBound, 2.508))
        #expect(close(odd[0].clip.lowerBound, 0) && close(odd[0].clip.upperBound, 1.503))
    }

    @Test func aSoundIsAsLoudAsItsVolumeAndSilentWhenMuted() throws {
        let asset = try Self.asset()
        let scene = Scene(length: .seconds(2)) {
            Audio(asset).volume(Track(Volume.full).linear(to: .silent, over: .seconds(2)))
        }
        let sound = try #require(Composition(scene, measure: CompositionTests.measure).sounds.first)
        #expect(sound.playing(at: .seconds(1))?.volume == Volume(clamping: 0.5))
        #expect(sound.playing(at: .seconds(1))?.moment == .seconds(1))
        let muted = Scene(length: .seconds(2)) { Audio(asset).muted() }
        #expect(Composition(muted, measure: CompositionTests.measure).sounds.isEmpty)
    }

    @Test func aVolumeIsOnTheTimeItsGivenOnAndVolumesMultiply() throws {
        let asset = try Self.asset()
        let fade = Track(Volume.full).linear(to: .silent, over: .seconds(2))
        func volume(at moment: Moment, @ElementBuilder _ elements: () -> Elements) throws -> Volume? {
            let scene = Scene(length: .seconds(4), elements)
            return try #require(Composition(scene, measure: CompositionTests.measure).sounds.first)
                .playing(at: moment)?.volume
        }
        // Before a time of its own, on the sound's time: at half speed, a second of the scene is half a second of it.
        #expect(try volume(at: .seconds(1)) { Audio(asset).volume(fade).playbackRate(0.5) } == Volume(clamping: 0.75))
        // After, on the scene's.
        #expect(try volume(at: .seconds(1)) { Audio(asset).playbackRate(0.5).volume(fade) } == Volume(clamping: 0.5))
        // Both: as loud as the two together.
        #expect(
            try volume(at: .seconds(1)) { Audio(asset).volume(fade).playbackRate(0.5).volume(fade) }
                == Volume(clamping: 0.375))
        // Muted after a time of its own, it's still silent.
        let muted = Scene(length: .seconds(2)) { Audio(asset).playbackRate(0.5).muted() }
        #expect(Composition(muted, measure: CompositionTests.measure).sounds.isEmpty)
    }

    @Test func aSoundDrawsNothingAndTakesNoRoom() throws {
        let asset = try Self.asset()
        func boxes(@ElementBuilder _ elements: () -> Elements) -> [Point] {
            let scene = Scene(length: .seconds(1)) { Stack(.vertical, spacing: 20) { elements() } }
            return Composition(scene, measure: CompositionTests.measure).picture(at: .start).items.all.compactMap {
                if case .rectangle(let rectangle) = $0 { rectangle.center } else { nil }
            }
        }
        let size = Size(width: 100, height: 50)
        let with = boxes {
            Rectangle().size(size)
            Audio(asset)
            Audio(asset).playbackRate(2).volume(0.5)
            Rectangle().size(size)
        }
        let without = boxes {
            Rectangle().size(size)
            Rectangle().size(size)
        }
        #expect(with == without && with.count == 2)
        let alone = Scene(length: .seconds(1)) { Audio(asset) }
        #expect(Composition(alone, measure: CompositionTests.measure).picture(at: .start).items.all.isEmpty)
    }
}

/// A clip at 29.97 frames a second, as cameras and broadcast make them: its frames are 1001 thirty-thousandths of a
/// second apart, which no fixed grid of a second's parts lands on.
struct NTSCClipTests {
    static func clip() throws -> VideoAsset {
        let file = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Clips/ntsc.mp4")
        return try VideoAsset(name: "ntsc", bytes: [UInt8](try Data(contentsOf: file)))
    }
    /// When a frame of it shows: exactly.
    static func moment(ofFrame index: Int) -> Moment { Moment(sinceStart: .seconds(index * 1001) / 30000) }

    @Test func eachFramesOwnMomentShowsThatFrame() throws {
        guard case .file(let bytes) = try Self.clip().source else { throw CancellationError() }
        let picture = try #require(VideoAsset.Samples(bytes))
        #expect(picture.samples.count == 30)
        for frame in 0..<30 {
            let moment = Self.moment(ofFrame: frame)
            #expect(picture.samples[picture.index(at: moment)].time == moment)
            // An instant short of it, as a time worked out at a rate can be, is still it.
            let short = moment.advanced(by: .zero - Duration(attoseconds: 1_000_000))
            #expect(picture.samples[picture.index(at: short)].time == moment)
            // Half a frame on, it's still showing.
            let later = moment.advanced(by: .seconds(1001) / 60000)
            #expect(picture.samples[picture.index(at: later)].time == moment)
        }
    }
}

/// Text set along a path. The test measure makes each character 10 points wide and each line 20 high, its baseline 15
/// down: a character's middle is 5 points above the path.
struct TextOnAPathTests {
    static var across: Path { Path("M 0 50 L 400 50", in: Size(width: 400, height: 100)) }
    static func scene(@ElementBuilder _ elements: () -> Elements) -> Scene {
        Scene(size: Size(width: 400, height: 200), length: .seconds(2), elements)
    }
    static func texts(_ scene: Scene, at moment: Moment = .start) -> [Picture.Text] {
        CompositionTests().texts(scene, at: moment)
    }
    static func close(_ a: Point, _ b: Point) -> Bool { abs(a.x - b.x) < 0.000_1 && abs(a.y - b.y) < 0.000_1 }

    @Test func eachCharacterSitsOnThePathTurnedTheWayItGoes() {
        // A path across the middle of the scene: the characters as they'd be in a line, on it.
        let along = Self.texts(Self.scene { Text("abc").on(Self.across).at(Point(x: 200, y: 100)) })
        #expect(along.map(\.string) == ["a", "b", "c"])
        #expect(zip(along, [5.0, 15, 25]).allSatisfy { Self.close($0.center, Point(x: $1, y: 95)) })
        #expect(along.allSatisfy { abs($0.rotation.radians) < 0.000_1 })
        // Down a path, turned a quarter, the tops of the characters towards its left, which is the scene's right.
        let down = Path("M 50 0 L 50 100", in: Size(width: 100, height: 100))
        let turned = Self.texts(Self.scene { Text("ab").on(down).at(Point(x: 50, y: 50)) })
        #expect(Self.close(turned[0].center, Point(x: 55, y: 5)) && Self.close(turned[1].center, Point(x: 55, y: 15)))
        #expect(turned.allSatisfy { abs($0.rotation.degrees - 90) < 0.000_1 })
    }

    @Test func itStartsWhereItsToldAndWhatsPastTheEndIsntDrawn() {
        let halfway = Self.texts(
            Self.scene { Text("abc").on(Self.across, from: .constant(0.5)).at(Point(x: 200, y: 100)) })
        #expect(Self.close(halfway[0].center, Point(x: 205, y: 95)))
        // 3 points from the end: no character's middle is on it.
        let off = Self.texts(
            Self.scene { Text("abc").on(Self.across, from: .constant(397.0 / 400)).at(Point(x: 200, y: 100)) })
        #expect(off.isEmpty)
        // Where it starts moves, and the characters with it.
        let moving = Self.scene {
            Text("abc").on(Self.across, from: Track(0.0).linear(to: 0.5, over: .seconds(1))).at(Point(x: 200, y: 100))
        }
        #expect(Self.close(Self.texts(moving, at: .seconds(1))[0].center, Point(x: 205, y: 95)))
    }

    @Test func whatFollowsACharacterFollowsItAlongThePath() {
        let scene = Self.scene {
            Text("abc").on(Self.across, from: Track(0.0).linear(to: 0.5, over: .seconds(1))).at(Point(x: 200, y: 100))
                .named("words")
            Rectangle().size(Size(width: 4, height: 4)).at(.place(of: "words", character: 1))
        }
        let boxes = { (moment: Moment) in CompositionTests().boxes(scene, at: moment) }
        #expect(Self.close(boxes(.start)[0].center, Point(x: 15, y: 95)))
        #expect(Self.close(boxes(.seconds(1))[0].center, Point(x: 215, y: 95)))
    }

    @Test func whatFollowsACharacterFollowsItRoundACorner() {
        // Along, then down: halfway through its move, the character is on the path, not cutting the corner.
        let corner = Path("M 0 0 L 100 0 L 100 100", in: Size(width: 100, height: 100))
        let scene = Self.scene {
            Text("abc").on(corner, from: Track(0.0).linear(to: 0.5, over: .seconds(1))).at(Point(x: 50, y: 50))
                .named("words")
            Rectangle().size(Size(width: 4, height: 4)).at(.place(of: "words", character: 1))
        }
        let (box, text) = (
            CompositionTests().boxes(scene, at: .milliseconds(500))[0], Self.texts(scene, at: .milliseconds(500))[1]
        )
        #expect(Self.close(text.center, Point(x: 65, y: -5)))
        #expect(Self.close(box.center, text.center))
    }

    @Test func revealedByWordsEachCharacterIsAsOpaqueAsItsWord() {
        let scene = Self.scene {
            Text("ab cd").on(Self.across).reveal(by: .words, .constant(0.5)).at(Point(x: 200, y: 100))
        }
        #expect(Self.texts(scene).map(\.opacity) == [.solid, .solid])
    }
}
