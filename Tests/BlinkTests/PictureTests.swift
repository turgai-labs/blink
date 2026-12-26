import Blink
import BlinkLayout
import Testing

/// The picture keeps what a scene declares: a scaled element's text is its text at its own size, drawn bigger, and a
/// shadow belongs to its element, turning and scaling with it, as SwiftUI's does.
struct PictureTests {
    static func picture(@ElementBuilder _ elements: () -> Elements) -> Picture {
        let scene = Scene(size: Size(width: 400, height: 300), length: .seconds(1)) { elements() }
        return Composition(scene, measure: CompositionTests.measure).picture(at: .start)
    }

    /// Text in an element scaled twice is 44-point text drawn twice as big, not 88-point text: a font is spaced
    /// differently at each size, and scaling doesn't change how a line is spaced.
    @Test func scaledTextKeepsItsOwnSizeAndItsScale() throws {
        let picture = Self.picture {
            Text("glass").font(.system(size: 44, weight: .bold)).scale(2).at(Point(x: 200, y: 150))
        }
        let texts = picture.everyItem.compactMap { item -> Picture.Text? in
            if case .text(let text) = item { text } else { nil }
        }
        let text = try #require(texts.first)
        #expect(text.font.size.points == 44)
        #expect(text.scale == 2)
    }

    /// A shadow 10 points below an element turned a quarter to the right falls 10 points to its left: it turns with
    /// the element, as it scales with it.
    @Test func aShadowTurnsWithItsElement() throws {
        let picture = Self.picture {
            Rectangle().size(Size(width: 40, height: 20)).fill(.white).shadow(color: .black, radius: 4, y: 10)
                .rotation(.degrees(90)).at(Point(x: 200, y: 150))
        }
        let filters = picture.everyItem.compactMap { item -> Picture.Filter? in
            if case .filtered(let filtered) = item { filtered.filter } else { nil }
        }
        guard case .shadow(_, _, let offset) = try #require(filters.first) else {
            Issue.record("no shadow")
            return
        }
        #expect(abs(offset.x - -10) < 1e-9 && abs(offset.y) < 1e-9, "offset \(offset)")
    }

    static func boxes(@ElementBuilder _ elements: () -> Elements) -> [Picture.Rectangle] {
        picture(elements).everyItem.compactMap { if case .rectangle(let rectangle) = $0 { rectangle } else { nil } }
    }

    static func filters(@ElementBuilder _ elements: () -> Elements) -> [Picture.Filter] {
        picture(elements).everyItem.compactMap { if case .filtered(let filtered) = $0 { filtered.filter } else { nil } }
    }

    /// An opacity given again is one inside the other, as SwiftUI's is: the element, in a group, drawn a quarter
    /// opaque.
    @Test func anOpacityGivenAgainIsOneInsideTheOther() throws {
        let node = try #require(Rectangle().size(Size(width: 10, height: 10)).opacity(0.5).opacity(0.5)._nodes.first)
        guard case .group = node.content else {
            Issue.record("not wrapped: \(node.content)")
            return
        }
        let boxes = Self.boxes { Rectangle().size(Size(width: 10, height: 10)).fill(.white).opacity(0.5).opacity(0.5) }
        #expect(boxes.map(\.opacity) == [0.25])
    }

    /// An element given padding, or an opacity after a filter, which wraps it, stays where it was placed.
    @Test func aWrappedElementStaysWhereItWasPlaced() {
        let padded = Self.boxes {
            Rectangle().size(Size(width: 40, height: 40)).fill(.white).at(Point(x: 300, y: 200)).padding(0)
        }
        #expect(padded.map(\.center) == [Point(x: 300, y: 200)])
        let faded = Self.boxes {
            Rectangle().size(Size(width: 40, height: 40)).fill(.white).at(Point(x: 300, y: 200)).blur(radius: 2)
                .opacity(0.5)
        }
        #expect(faded.map(\.center) == [Point(x: 300, y: 200)])
    }

    /// A filter works on the element's picture as it's drawn: given after a scale, it isn't scaled; given before, it
    /// is, with everything it's on.
    @Test func aFilterIsAsBigAsWhereItsGiven() {
        let after = Self.filters { Rectangle().size(Size(width: 20, height: 20)).fill(.white).scale(2).blur(radius: 5) }
        let before = Self.filters {
            Rectangle().size(Size(width: 20, height: 20)).fill(.white).blur(radius: 5).scale(2)
        }
        guard case .blur(let small) = after.first, case .blur(let large) = before.first else {
            Issue.record("no blur")
            return
        }
        #expect(small.points == 5 && large.points == 10)
    }

    /// A shadow given after a turn falls straight down, as SwiftUI's does: the picture it's the shadow of is already
    /// turned.
    @Test func aShadowAfterATurnFallsStraightDown() throws {
        let filters = Self.filters {
            Rectangle().size(Size(width: 40, height: 20)).fill(.white).rotation(.degrees(90))
                .shadow(color: .black, radius: 4, y: 10)
        }
        guard case .shadow(_, _, let offset) = try #require(filters.first) else {
            Issue.record("no shadow")
            return
        }
        #expect(abs(offset.x) < 1e-9 && abs(offset.y - 10) < 1e-9, "offset \(offset)")
    }
}
