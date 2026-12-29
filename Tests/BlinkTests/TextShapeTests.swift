import Blink
import BlinkWeb
import Testing

@_spi(Reading) @testable import BlinkLayout

/// Text painted as a shape, its letters each a box 8 wide and 10 high standing on the baseline, 10 apart.
struct TextShapeTests {
    static var measure: Measure {
        let letter = Path("M0 0L0 -10L8 -10L8 0Z", in: Size(width: 8, height: 10))
        return Measure(
            { string, font, width in
                CompositionTests.measure.lines(string, font, width).map { line in
                    let characters = Array(line.string)
                    return Measure.Line(
                        line.string, size: line.size, baseline: line.baseline, offsets: line.offsets,
                        glyphs: characters.indices.filter { !characters[$0].isWhitespace }.map {
                            Measure.Glyph(.init(face: "boxes", id: 0), at: Point(x: Double($0) * 10, y: 0))
                        })
                }
            }, outline: { _ in Layer.Path(letter) })
    }
    /// Laying out asks how big a text is more than once: its engine is asked for each line only the first time.
    @Test func eachLineIsMeasuredOnce() {
        var asked: [String] = []
        let measure = Measure { string, font, width in
            asked.append("\(string) \(width?.points ?? 0)")
            return CompositionTests.measure.lines(string, font, width)
        }
        let scene = ShapeTests.scene {
            Stack(.vertical, spacing: 10) {
                Text("One")
                Text("Two")
                Text("One")
            }
        }
        _ = Composition(scene, measure: measure)
        #expect(!asked.isEmpty && Set(asked).count == asked.count)
    }
    /// Each character is set where layout has it, so no browser's own spacing moves it; those drawn joined, together.
    @Test func svgSetsEachCharacterWhereLayoutHasIt() {
        let measure = Measure { string, font, width in
            CompositionTests.measure.lines(string, font, width).map { line in
                Measure.Line(
                    line.string, size: line.size, baseline: line.baseline, offsets: line.offsets,
                    starts: [.init(character: 0, at: 0), .init(character: 1, at: 9), .init(character: 2, at: 21)])
            }
        }
        let drawing = SVGRenderer.drawing(of: Composition(ShapeTests.scene { Text("ab->") }, measure: measure))
        #expect(drawing.contains("<tspan x=\"0 9\""))
        #expect(drawing.contains(">ab</tspan><tspan x=\"21\""))
        #expect(drawing.contains(">-&gt;</tspan>"))
    }
    #if canImport(CoreText)
        /// The room is between the characters, none after the last: three have two gaps, at any size.
        @Test(arguments: [(Distance(40), -0.05), (80, -0.05), (40, 0.1), (40, 0)])
        func trackingAddsRoomBetweenCharacters(_ size: Distance, _ tracking: Double) throws {
            let font = Font.system(size: size)
            let plain = try #require(Measure.coreText.lines("HHH", font, nil).first)
            let set = try #require(Measure.coreText.lines("HHH", font.tracking(tracking), nil).first)
            let room = tracking * size.points
            #expect(abs(set.size.width.points - plain.size.width.points - 2 * room) < 0.01)
            #expect(set.size.height == plain.size.height)
            #expect(set.starts.count == 3)
            for (place, (one, other)) in zip(set.starts, plain.starts).enumerated() {
                #expect(abs(one.across - other.across - Double(place) * room) < 0.01)
            }
        }
        @Test func aRecordedMeasureTellsTrackingsApart() {
            let (record, font) = (Measure.Record(), Font.system(size: 40))
            let measure = Measure.coreText.recording(into: record)
            let widths = [0, -0.04].map { measure.lines("Turgai", font.tracking($0), nil)[0].size.width }
            let again = Measure.replaying(record.answers)
            #expect(widths[0] > widths[1])
            #expect([0, -0.04].map { again.lines("Turgai", font.tracking($0), nil)[0].size.width } == widths)
        }
        /// Weight and tracking are each kept as the other is given.
        @Test func aFontKeepsItsTrackingAtAnotherWeight() {
            #expect(Font.system(size: 20).tracking(0.06).weight(.bold) == .system(size: 20, weight: .bold).tracking(0.06))
        }
        /// Parted, joined letters and emoji fall apart.
        @Test(arguments: [("AV", [0, 1]), ("a👩‍👩‍👧b", [0, 1, 2]), ("سلام", [0])])
        func coreTextKeepsTogetherWhatItDrawsJoined(_ string: String, _ starts: [Int]) {
            let lines = Measure.coreText.lines(string, .system(size: 40), nil)
            #expect(lines.map { $0.starts.map { $0.character } } == [starts])
        }
    #endif
    static func composition(_ element: some Element) -> Composition {
        Composition(ShapeTests.scene { element }, measure: measure)
    }
    static func paths(_ element: some Element, at moment: Moment = .start) -> [Picture.PaintedPath] {
        composition(element).picture(at: moment).everyItem.compactMap {
            if case .path(let path) = $0 { path } else { nil }
        }
    }
    /// How far across a path goes, and down.
    static func bounds(_ path: Layer.Path) -> (x: ClosedRange<Double>, y: ClosedRange<Double>) {
        let points = path.subpaths.flatMap { part in
            [part.start]
                + part.segments.compactMap {
                    switch $0 {
                    case .move(let to), .line(let to), .quadratic(_, let to), .cubic(_, _, let to): to
                    case .close: nil
                    }
                }
        }
        let (xs, ys) = (points.map { $0.x }, points.map { $0.y })
        return (xs.min()!...xs.max()!, ys.min()!...ys.max()!)
    }
    static var across: LinearGradient { .linearGradient([.white, .black], from: .leading, to: .trailing) }

    @Test func textInOneColourStaysText() {
        for text in [Self.composition(Text("ab")), Self.composition(Text("ab").fill(.black))] {
            let items = text.picture(at: .start).items.all
            #expect(items.count == 1)
            guard case .text(let drawn)? = items.first else {
                Issue.record("not text")
                return
            }
            #expect(drawn.string == "ab")
        }
    }

    /// Where the text would be: 20 wide and 20 high in the middle of 400 by 200, its baseline 15 down.
    @Test func paintedTextIsItsLettersWhereTheTextWouldBe() throws {
        let path = try #require(Self.paths(Text("ab").fill(Self.across)).first)
        #expect(path.path.subpaths.count == 2)
        #expect(Self.bounds(path.path) == (190...208, 95...105))
        guard case .gradient(let gradient) = path.paint else {
            Issue.record("not a gradient")
            return
        }
        #expect(gradient.start.x == 190 && gradient.end.x == 210)
    }

    @Test func paintedTextWrapsAsTextDoes() throws {
        let text = Text("ab cd").fill(Self.across).frame(width: 30)
        let path = try #require(Self.paths(text).first)
        #expect(Self.bounds(path.path) == (190...208, 85...115))
    }

    /// A stroke goes over a colour the text was given, and stands alone on one given none.
    @Test func aStrokeGoesOverTheTextsColour() {
        #expect(Self.paths(Text("a").stroke(.white)).map { $0.stroke == nil } == [false])
        #expect(Self.paths(Text("a").color(.black).stroke(.white)).map { $0.stroke == nil } == [true, false])
    }

    /// Each letter as opaque as its share, one gradient across them all, and a trim running through them in turn.
    @Test func revealedLettersShareOnePaint() {
        let half = Animated.constant(0.75)
        let paths = Self.paths(Text("ab").reveal(by: .characters, half).stroke(Self.across, width: 1).trim(to: half))
        #expect(paths.map { $0.opacity.value } == [1, 0.5])
        #expect(paths.map { $0.stroke?.to } == [1, 0.5])
        let starts = paths.map { path in if case .gradient(let gradient) = path.paint { gradient.start.x } else { 0.0 }
        }
        #expect(starts == [190, 190])
    }

    /// Letters are an outline as any other: at a size, in a morph, and in a pane of glass.
    @Test func lettersAreAnOutlineAsAnyOther() throws {
        let sized = try #require(Self.paths(Text("a").size(Size(width: 100, height: 200))).first)
        #expect(Self.bounds(sized.path).x == 150...230)
        let morph = Morph(from: Text("a"), to: .rect, progress: 0.5).frame(width: 100, height: 200)
        let between = try #require(Self.paths(morph).first)
        #expect(Self.bounds(between.path).x == 150...240)
        let glass = Self.paths(Rectangle().size(Size(width: 40, height: 40)).glassEffect(.regular, in: Text("a")))
        #expect(glass.count == 1)
    }

    /// Going down a straight path, a letter is turned with it; beyond its end, it isn't there.
    @Test func paintedLettersTurnAlongAPath() throws {
        let down = Path("M50 0L50 100", in: Size(width: 100, height: 100))
        let whole = try #require(Self.paths(Text("ab").on(down).fill(Self.across)).first)
        #expect(whole.path.subpaths.count == 2)
        let (x, y) = Self.bounds(whole.path)
        #expect(abs(x.lowerBound - 200) < 1e-6 && abs(x.upperBound - 210) < 1e-6)
        #expect(abs(y.lowerBound - 50) < 1e-6 && abs(y.upperBound - 68) < 1e-6)
        let late = try #require(Self.paths(Text("ab").on(down, from: 0.9).fill(Self.across)).first)
        #expect(late.path.subpaths.count == 1)
    }

    @Test func svgDrawsPaintedLettersAndStillSaysThem() {
        let plain = SVGRenderer.drawing(of: Self.composition(Text("ab").fill(.white)))
        #expect(plain.contains("<text") && !plain.contains("<path"))
        let painted = SVGRenderer.drawing(of: Self.composition(Text("ab").fill(Self.across)))
        #expect(painted.contains("<path") && painted.contains("fill=\"url(#blink-gradient"))
        #expect(painted.contains("fill=\"transparent\"") && painted.contains(">ab</tspan>"))
        // Along a path too, in one piece, so it's copied as it's written.
        let line = Path("M0 50L100 50", in: Size(width: 100, height: 100))
        let along = SVGRenderer.drawing(of: Self.composition(Text("ab").on(line).fill(Self.across)))
        #expect(along.contains("<textPath") && along.contains(">ab</textPath>"))
    }
}

#if canImport(CoreText)
    import BlinkCoreText
    import CoreText

    extension TextShapeTests {
        /// The system's typeface builds an "a" and a "k" of pieces that overlap: a stroke follows the letters alone.
        @Test func lettersHaveNoSeams() throws {
            let scene = ShapeTests.scene { Text("ak").stroke(.white) }
            let items = Composition(scene, measure: .coreText).picture(at: .start).items.all
            guard case .path(let drawn)? = items.first else {
                Issue.record("not outlines")
                return
            }
            // An "a" is its edge and its bowl's; a "k" its edge.
            #expect(drawn.path.subpaths.count == 3)
        }

        /// A letter with nothing to join is drawn on from where its typeface starts it.
        @Test func aLetterStartsWhereItsTypefaceStartsIt() throws {
            let font = Font.system(size: 100).coreText
            var (character, glyph) = (Array("w".utf16)[0], CGGlyph(0))
            #expect(CTFontGetGlyphsForCharacters(font, &character, &glyph, 1))
            let own = try #require(CTFontCreatePathForGlyph(font, glyph, nil))
            var starts: [CGPoint] = []
            own.applyWithBlock { if $0.pointee.type == .moveToPoint { starts.append($0.pointee.points[0]) } }
            let scene = ShapeTests.scene { Text("w").font(.system(size: 100)).stroke(.white) }
            let composition = Composition(scene, measure: .coreText)
            guard case .path(let drawn)? = composition.picture(at: .start).items.all.first,
                let line = Measure.coreText.lines("w", .system(size: 100), nil).first
            else {
                Issue.record("not outlines")
                return
            }
            // The scene's middle, back to the line's left and its baseline.
            let left = 200 - line.size.width.points / 2
            let baseline = 100 - line.size.height.points / 2 + line.baseline.points
            #expect(abs(drawn.path.start.x - left - starts[0].x) < 0.01)
            #expect(abs(drawn.path.start.y - baseline + starts[0].y) < 0.01)
        }
    }
#endif
