import Blink
import BlinkLayout
import Testing

@testable import BlinkWeb

struct SVGClipTests {
    /// A blue square seen through something, for a second, its text set by an engine whose every glyph is a square.
    static func drawing(@ElementBuilder through mask: () -> Elements) -> String {
        let mask = mask()
        let scene = Scene(size: Size(width: 200, height: 200), length: .seconds(1)) {
            Rectangle().size(Size(width: 200, height: 200)).fill(Color(sRGB: 0x0a84ff)).mask { mask }
        }
        return SVGRenderer.drawing(of: Composition(scene, measure: TextShapeTests.measure))
    }
    static var dot: some Shape { Circle().size(Size(width: 50, height: 50)) }
    static var fading: Track<Opacity> {
        Track(0).hold(for: .milliseconds(400)).linear(to: 1, over: .milliseconds(200)).hold(for: .milliseconds(400))
    }

    /// One solid shape only cuts, so it's a clip, however it moves and whatever it's in; and so is a text, its letters
    /// one path.
    @Test func whatOnlyCutsIsAClip() {
        let drawings = [
            Self.drawing { Self.dot.fill(.white) },
            Self.drawing { Self.dot.fill(.linearGradient([.white, .black], from: .top, to: .bottom)) },
            Self.drawing { Stack(.layered) { Self.dot.scale(Track<Scale>(1).linear(to: 3, over: .seconds(1))) } },
            Self.drawing { Text("Blink") },
            Self.drawing { Text("Blink").fill(.linearGradient([.white, .black], from: .top, to: .bottom)) },
        ]
        for drawing in drawings {
            #expect(drawing.contains("<clipPath") && drawing.contains("clip-path=") && !drawing.contains("<mask"))
        }
    }

    /// Whatever is soft, always see-through or an edge only stays a mask, and so do several shapes, which Safari draws
    /// no faster as a clip.
    @Test func otherMasksStayMasks() {
        let drawings = [
            Self.drawing { Self.dot.opacity(0.5) },
            Self.drawing { Self.dot.fill(Color.white.with(alpha: 0.5)) },
            Self.drawing {
                Self.dot.fill(.linearGradient([.white, Color.white.with(alpha: 0)], from: .top, to: .bottom))
            },
            Self.drawing { Self.dot.blur(radius: 4) },
            Self.drawing { Self.dot.stroke(.white, width: 4) },
            Self.drawing { Text("Blink 🏀") },
            Self.drawing {
                Self.dot
                Self.dot
            },
        ]
        for drawing in drawings {
            #expect(drawing.contains("<mask") && drawing.contains("mask=") && !drawing.contains("<clipPath"))
        }
    }

    /// What fades in isn't drawn before it, is blended while it fades, and is clipped to once it's opaque.
    @Test func aFadingMaskIsBlendedOnlyWhileItFades() throws {
        let drawings = [
            Self.drawing { Self.dot.opacity(Self.fading) },
            Self.drawing { Text("Blink").reveal(by: .characters, Self.fading.map(\.value)) },
            Self.drawing {
                Text("Blink").reveal(by: .characters, Self.fading.map(\.value))
                    .fill(.linearGradient([.white, .black], from: .top, to: .bottom))
            },
        ]
        for drawing in drawings {
            #expect(drawing.contains("attributeName=\"display\" values=\"none;inline\" keyTimes=\"0;0.4\""))
            #expect(drawing.contains("attributeName=\"mask\" values=\"none;url(#"))
            #expect(drawing.contains("attributeName=\"clip-path\" values=\"none;url(#"))
        }
        // Letters fade in as the outlines they're clipped to, not as text the browser would set a little apart.
        for drawing in drawings.dropFirst() {
            let mask = try #require(drawing.split(separator: "<mask").last?.split(separator: "</mask>").first)
            #expect(mask.contains("<path") && !mask.contains("<text"))
        }
    }

    /// A clip holds no groups: its shape carries every move it's in, those from the first that changes on added in
    /// their order.
    @Test func aClippedShapeCarriesItsMoves() throws {
        let drawing = Self.drawing {
            Stack(.layered) { Self.dot.scale(Track<Scale>(1).linear(to: 3, over: .seconds(1))) }
        }
        let clip = try #require(drawing.split(separator: "<clipPath").last?.split(separator: "</clipPath>").first)
        #expect(!clip.contains("<g"))
        #expect(clip.contains("transform=\"translate("))
        #expect(clip.contains("type=\"scale\" additive=\"sum\""))
    }

    /// What a run hasn't started isn't in the drawing until then, rather than only unseen.
    @Test func whatHasntStartedIsntThere() {
        let scene = Scene(size: Size(width: 200, height: 200), length: .seconds(1)) {
            Run(from: .start + .milliseconds(500)) { Self.dot }
        }
        let drawing = SVGRenderer.drawing(of: Composition(scene, measure: TextShapeTests.measure))
        #expect(drawing.contains("attributeName=\"display\" values=\"none;inline\" keyTimes=\"0;0.5\""))
    }
}
