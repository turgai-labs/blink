import Blink
import BlinkLayout
import Testing

@testable import BlinkWeb

struct SVGGlassRimTests {
    static func drawing(_ glass: some Element) -> String {
        let scene = Scene(size: Size(width: 400, height: 400), length: .seconds(1)) {
            glass.at(Point(x: 200, y: 200))
        }
        return SVGRenderer.drawing(of: Composition(scene, measure: CompositionTests.measure))
    }
    static func growing(to side: Double) -> Track<Size> {
        Track(Size(width: 60, height: 60)).linear(
            to: Size(width: Distance(clamping: side), height: Distance(clamping: side)), over: .seconds(1))
    }
    /// What each animation in a drawing goes through, and when, parted as a browser parts them.
    static func animations(_ drawing: String, of name: String? = nil) -> [(values: [Substring], times: [Substring])] {
        func list(_ element: Substring, _ attribute: String) -> [Substring] {
            guard let from = element.firstRange(of: " \(attribute)=\"")?.upperBound else { return [] }
            return element[from...].prefix { $0 != "\"" }.split(separator: ";", omittingEmptySubsequences: false)
        }
        return drawing.split(separator: "<animate").dropFirst()
            .filter { element in name.map { element.contains("attributeName=\"\($0)\"") } ?? true }
            .map { (list($0, "values"), list($0, "keyTimes")) }
    }

    /// A browser ignores an animation whose values aren't as many as its times, when it says any.
    @Test func everyAnimationHasAValueForEachTime() {
        for glass in [Glass.clear, .regular] {
            let animations = Self.animations(Self.drawing(Circle().size(Self.growing(to: 300)).glass(glass)))
            #expect(!animations.isEmpty)
            for animation in animations where !animation.times.isEmpty {
                #expect(animation.values.count == animation.times.count)
            }
        }
    }

    /// A circle's rim is as thick at every size, so it has its own picture at each.
    @Test func aGrowingCirclesRimIsDrawnAtEachSize() throws {
        let drawing = Self.drawing(Circle().size(Self.growing(to: 300)).glass(.clear))
        let pictures = try #require(Self.animations(drawing, of: "href").first)
        #expect(Set(pictures.values).count > 20)
        #expect(pictures.values.allSatisfy { $0.hasPrefix("data:image/svg+xml,") })
    }

    /// However big it grows, its pictures are lines of text, not pixels.
    @Test func aBigCirclesPageIsNoBiggerThanASmallOnes() {
        let (small, big) = (
            Self.drawing(Circle().size(Self.growing(to: 300)).glass(.clear)).utf8.count,
            Self.drawing(Circle().size(Self.growing(to: 1500)).glass(.clear)).utf8.count
        )
        #expect(big < small * 5 / 4)
    }

    /// The area its filter works in follows it, whole points at a time, and stays within what the scene shows.
    @Test func aGlasssAreaFollowsItWithinTheScene() throws {
        let drawing = Self.drawing(Circle().size(Self.growing(to: 5000)).glass(.clear))
        let filter = try #require(drawing.split(separator: "<filter").dropFirst().first)
        let widths = try #require(Self.animations(String(filter), of: "width").first).values.compactMap { Double($0) }
        #expect(widths[0] < 400 && widths == widths.map { $0.rounded() })
        // The scene, what's read around it, and how far the circle's edge goes until the next step.
        #expect(widths.allSatisfy { $0 <= 400 + 2 * 65 + 90 })
    }
}
