import Blink
@_spi(Reading) import BlinkLayout
import BlinkWeb
import Elementary
import Testing

/// A picture holds what can be seen at its moment, and nothing else.
struct SeenTests {
    static func composition(@ElementBuilder _ elements: () -> Elements) -> Composition {
        Composition(
            Scene(size: Size(width: 200, height: 100), length: .seconds(2), elements),
            measure: CompositionTests.measure)
    }
    static var dot: some Element { Rectangle().size(Size(width: 20, height: 20)).fill(.white) }
    static var later: Track<Opacity> { Track(0).hold(for: .seconds(1)).linear(to: 1, over: .milliseconds(500)) }

    /// Faded out, clear, held by what's faded out, seen through nothing: none of it is there.
    @Test func whatCantBeSeenIsntInThePicture() {
        let clear = Color(sRGB: 0xffffff, alpha: 0)
        let scene = Self.composition {
            Self.dot.opacity(0)
            Rectangle().size(Size(width: 200, height: 100)).fill(clear)
            Group { Self.dot }.opacity(Self.later)
            Self.dot.opacity(0).blur(radius: 4)
            Self.dot.mask { Self.dot.opacity(0) }
            Self.dot
        }
        #expect(scene.picture(at: .start).items.all.count == 1)
        #expect(scene.picture(at: .seconds(2)).items.all.count == 2)
    }

    /// What's placed by something unseen is still placed by it.
    @Test func whatIsUnseenStillPlacesOthers() throws {
        let scene = Self.composition {
            Self.dot.named("mark").at(Point(x: 150, y: 30)).opacity(0)
            Self.dot.at(.place(of: "mark"))
        }
        let items = scene.picture(at: .start).items.all
        try #require(items.count == 1)
        guard case .rectangle(let rectangle) = items[0] else { throw Missing() }
        #expect(rectangle.center == Point(x: 150, y: 30))
    }
    struct Missing: Error {}

    /// Moving while it's unseen changes nothing.
    @Test func nothingChangesWhileItsUnseen() {
        let scene = Self.composition {
            Self.dot.opacity(Self.later)
                .at(Track(Point(x: 20, y: 50)).linear(to: Point(x: 180, y: 50), over: .seconds(2)))
        }
        #expect(scene.layers[0].change(during: .start ... .milliseconds(900)) == .none)
        #expect(scene.layers[0].change(during: .milliseconds(900) ... .milliseconds(1200)) != .none)
    }

    /// Before it comes and once it's gone, it can't be seen, and what a page has of it is there whenever a picture shows it.
    @Test func whatsShownIsInThePageAtThatMoment() {
        let scene = Self.composition {
            Self.dot.opacity(Self.later)
            Run(from: .milliseconds(500), end: .after(.milliseconds(700))) { Self.dot.at(Point(x: 150, y: 30)) }
        }
        for held in scene.pieces(apart: { _ in true }).map(\.layers) {
            let stretches = Composition.joined(
                held.flatMap { $0.layer.lives(during: scene.whole) }, until: scene.whole.upperBound)
            #expect(!stretches.isEmpty && stretches != [scene.whole])
            for frame in scene.scene.frames {
                let moment = scene.scene.rate.moment(of: frame)
                let isDrawn = !scene.picture(of: held, at: moment).items.all.isEmpty
                #expect(!isDrawn || stretches.contains { $0.contains(moment) })
            }
        }
    }

    /// A page's pieces say how far through its scrolling each comes and goes, a little early and late.
    @Test func aPageSaysWhenEachPieceIsThere() {
        let page = SceneSVG(
            Self.composition {
                Self.dot
                Self.dot.opacity(Self.later).at(Point(x: 20, y: 50))
            }, playing: .scrolling(ScrollSection("story"))
        ).render()
        // It appears from a second in, half of the way: there from three quarters of one, to the end.
        #expect(page.contains(" data-blink-seen=\"0.375\""))
        #expect(page.contains("--blink-at") && page.contains("animation-name:blink-at"))
    }

    // MARK: Behind something

    static func square(_ side: Double, at point: Point = Point(x: 100, y: 50)) -> some Element {
        Rectangle().size(Size(width: Distance(clamping: side), height: Distance(clamping: side))).fill(.white).at(point)
    }
    static var cover: Painted { Rectangle().size(Size(width: 200, height: 100)).fill(Color(sRGB: 0x203040)) }
    static func count(@ElementBuilder _ elements: () -> Elements) -> Int {
        composition(elements).picture(at: .start).everyItem.count
    }

    /// All of it under something that's nowhere see-through: it isn't there.
    @Test func whatsBehindSomethingSolidIsntInThePicture() {
        #expect(
            Self.count {
                Self.square(20)
                Self.square(30, at: Point(x: 40, y: 40))
                Self.cover
            } == 1)
        // Something turned is as solid as it was: what's inside it as it's turned isn't there either.
        #expect(
            Self.count {
                Self.square(20)
                Self.cover.rotation(.degrees(10))
            } == 1)
    }

    /// Only part of it covered, or covered by what can be seen through: it's there.
    @Test func whatShowsPastOrThroughWhatsInFrontStays() {
        // Reaching out from under it.
        #expect(
            Self.count {
                Self.square(60)
                Self.square(40)
            } == 2)
        // Under something half see-through, and something that's only an edge.
        #expect(
            Self.count {
                Self.square(20)
                Self.cover.opacity(0.5)
            } == 2)
        #expect(
            Self.count {
                Self.square(20)
                Rectangle().size(Size(width: 200, height: 100)).stroke(.white)
            } == 2)
        // Under a round corner, which covers nothing.
        #expect(
            Self.count {
                Self.square(10, at: Point(x: 5, y: 5))
                RoundedRectangle(cornerRadius: 40).size(Size(width: 200, height: 100)).fill(.white)
            } == 2)
    }

    /// As big as what's over it, away from the scene's edge: its edge may show at the other's, so it stays.
    @Test func anEdgeUnderAnEdgeStays() {
        #expect(
            Self.count {
                Self.square(40)
                Self.square(40)
            } == 2)
        #expect(
            Self.count {
                Self.square(36)
                Self.square(40)
            } == 1)
    }

    /// What's made from what's behind it keeps what's behind it, whatever else is in front.
    @Test func whatsSeenThroughGlassStays() {
        // The square is under the small cover, and behind the glass, which shows past the cover.
        #expect(
            Self.count {
                Self.square(20)
                Rectangle().size(Size(width: 120, height: 60)).glass()
                Self.square(40)
            } == 4)
        // Glass that's all behind the cover goes with what's behind it.
        #expect(
            Self.count {
                Self.square(20)
                Rectangle().size(Size(width: 60, height: 30)).glass()
                Self.cover
            } == 1)
    }

    /// Inside a mask, what's under another thing there goes too: the mask, what it shows, and its own one thing.
    @Test func whatAMaskHoldsIsLeftOutTheSameWay() {
        #expect(
            Self.count {
                Stack(.layered) {
                    Self.square(20)
                    Self.square(60)
                }
                .mask { Rectangle().size(Size(width: 80, height: 80)) }
            } == 3)
    }

    /// What's behind a thing is what's drawn before it that reaches into where it is: not what's in front of it, nor
    /// what's behind it somewhere else.
    @Test func whatsBehindAThing() throws {
        let picture = Self.composition {
            Self.square(20, at: Point(x: 30, y: 30)).named("far")
            Self.square(20, at: Point(x: 100, y: 50)).named("under")
            Self.square(40).named("pane").opacity(0.5)
            Self.square(10).named("over")
        }.picture(at: .start)
        let items = picture.items.all
        try #require(items.count == 4)
        #expect(picture.behind(items[2].identity) == [items[1]])
        // Nothing's drawn before the first.
        #expect(picture.behind(items[0].identity).isEmpty)
    }

    /// Anything in a picture says how far it reaches and whether it reads what's behind it.
    @Test func whatsInAPictureCanBeAsked() throws {
        let items = Self.composition {
            RoundedRectangle(cornerRadius: 10).size(Size(width: 100, height: 60)).fill(.white).at(Point(x: 60, y: 40))
            Rectangle().size(Size(width: 40, height: 40)).glass().at(Point(x: 160, y: 50))
        }.picture(at: .start).items.all
        try #require(items.count == 2)
        let (rounded, glass): (any Pictured, any Pictured) = (items[0], items[1])
        #expect(rounded.reach == Rect(origin: Point(x: 10, y: 10), size: Size(width: 100, height: 60)))
        #expect(!rounded.readsBehind && glass.readsBehind)
    }
}
