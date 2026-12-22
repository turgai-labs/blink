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
            Box(size: Size(width: 40, height: 20)).fill(.white).shadow(color: .black, radius: 4, y: 10)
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
}
