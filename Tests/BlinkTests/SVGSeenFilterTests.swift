import Blink
import BlinkLayout
import Testing

@testable import BlinkWeb

/// A browser works over all of a filter's area, seen or not: so what's softened inside a mask is softened only as far
/// as the mask lets through, and that follows the mask as it moves.
struct SVGSeenFilterTests {
    private static let size = Size(width: 600, height: 400)

    private static func drawing(@ElementBuilder _ elements: () -> Elements) -> String {
        SVGRenderer.drawing(
            of: Composition(Scene(size: size, length: .seconds(1), elements), measure: CompositionTests.measure))
    }

    /// A filter's area: where it starts and how big it is, at the drawing's start.
    private static func area(in drawing: String) -> (x: Double, y: Double, width: Double, height: Double)? {
        guard
            let found = drawing.firstMatch(
                of: /<filter [^>]*x="([-0-9.]+)" y="([-0-9.]+)" width="([0-9.]+)" height="([0-9.]+)"/),
            let x = Double(found.output.1), let y = Double(found.output.2), let width = Double(found.output.3),
            let height = Double(found.output.4)
        else { return nil }
        return (x, y, width, height)
    }

    private static var wall: some Element { Rectangle().fill(Color(sRGB: 0x2864e8)).size(size) }

    @Test func softenedInsideAMaskOnlyAsFarAsItLetsThrough() throws {
        let drawing = Self.drawing {
            Self.wall.blur(radius: 10).mask { Circle().size(Size(width: 100, height: 100)).at(Point(x: 200, y: 150)) }
        }
        let area = try #require(Self.area(in: drawing))
        // The circle, and three deviations past it on every side.
        #expect(area.x == 120 && area.y == 70 && area.width == 160 && area.height == 160)
    }

    @Test func itsAreaFollowsAMaskThatMoves() throws {
        let drawing = Self.drawing {
            Self.wall.blur(radius: 10).mask {
                Circle().size(Size(width: 100, height: 100))
                    .at(Track(Point(x: 100, y: 150)).linear(to: Point(x: 500, y: 150), over: .seconds(1)))
            }
        }
        let area = try #require(Self.area(in: drawing))
        #expect(area.width < 200 && area.height == 160)
        // Where it is changes with the mask; how tall it is doesn't.
        #expect(drawing.contains(/<filter [^>]*><animate attributeName="x"/))
        #expect(!drawing.contains(/<filter [^>]*>(<animate [^>]*>)*<animate attributeName="height"/))
    }

    /// What's softened needn't be what the mask is on: here it's a stack of two, held by a layer between.
    @Test func aMaskFurtherOutCountsToo() throws {
        let drawing = Self.drawing {
            Stack(.layered) {
                Self.wall
                Circle().fill(Color(sRGB: 0xfff3d6)).size(Size(width: 60, height: 60))
            }
            .blur(radius: 10)
            .mask { Circle().size(Size(width: 100, height: 100)).at(Point(x: 200, y: 150)) }
        }
        let area = try #require(Self.area(in: drawing))
        #expect(area.x == 120 && area.y == 70 && area.width == 160 && area.height == 160)
    }

    @Test func withNoMaskItsAreaIsAsItWas() throws {
        let area = try #require(Self.area(in: Self.drawing { Self.wall.blur(radius: 10) }))
        #expect(area.x == -630 && area.width == 1860)
    }

    @Test func aMaskThatMayShowPastItsFrameLeavesItAsItWas() throws {
        let drawing = Self.drawing {
            Self.wall.blur(radius: 10).mask { Text("A").font(.system(size: 120)).at(Point(x: 200, y: 150)) }
        }
        let area = try #require(Self.area(in: drawing))
        #expect(area.width == 1860)
    }
}
