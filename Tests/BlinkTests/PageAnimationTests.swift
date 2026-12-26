import Blink
@_spi(Reading) import BlinkLayout
import Elementary
import Testing

@testable import BlinkWeb

/// A chat's reply, wherever it is: it rises as it fades in, stays, and fades out.
extension Movable {
    fileprivate func arrives() -> Moved {
        offset(
            Track(Point(x: 0, y: 8)).hold(for: .milliseconds(2560)).linear(to: .zero, over: .milliseconds(480))
        )
        .opacity(
            Track(0).hold(for: .milliseconds(2560)).linear(to: 1, over: .milliseconds(480))
                .hold(for: .milliseconds(4320)).linear(to: 0, over: .milliseconds(640)))
    }
}

struct PageAnimationTests {
    static func css(
        playing: Playback = .loop, _ motion: (PageElement) -> PageElement
    ) -> String {
        PageAnimation(over: .seconds(8), playing: playing, motion).css
    }

    /// Its styles once, and nothing beside the elements that have it.
    @Test func aPageWritesAMotionOnceForAllItMoves() {
        let arrives = PageAnimation(over: .seconds(8)) { $0.arrives() }
        let page = div {
            style { arrives }
            p(.class("bubble"), .animated(arrives)) { "One" }
            p(.class("bubble"), .animated(arrives)) { "Two" }
        }.render()
        #expect(
            page == "<div><style>\(arrives.css)</style><p class=\"bubble \(arrives.name)\">One</p>"
                + "<p class=\"bubble \(arrives.name)\">Two</p></div>")
        #expect(
            arrives.css.hasPrefix(":where(.\(arrives.name)){animation:8s linear infinite both;animation-name:blink-"))
        #expect(
            arrives.css.contains(
                "{0%{translate:0px 8px}32%{translate:0px 8px}38%{translate:0px 0px}100%{translate:0px 0px}}"))
        #expect(arrives.css.contains("{0%{opacity:0}32%{opacity:0}38%{opacity:1}92%{opacity:1}100%{opacity:0}}"))
    }

    /// The same motion does the same to something a scene draws.
    @Test func aSceneAndAPageMoveAlike() throws {
        let scene = Scene(size: Size(width: 200, height: 200), length: .seconds(8)) {
            Circle().size(Size(width: 20, height: 20)).fill(.white).arrives().at(Point(x: 10, y: 10))
        }
        let drawing = SVGRenderer.drawing(
            of: Composition(scene, measure: CompositionTests.measure), playing: .scrolling(ScrollSection("chat")))
        let fade = try #require(Self.css { $0.arrives() }.split(separator: "@keyframes ").last)
        #expect(
            drawing.contains(fade)
                && drawing.contains("32%{transform:translate(0px,8px)}38%{transform:translate(0px,0px)}"))
    }

    /// A spring past an opacity of 1 is stopped there before another opacity takes its share of it, as a scene's is.
    @Test func opacitiesMultiplyAsAScenesDo() {
        func both<Value: Movable>(_ element: Value) -> Value.Moved {
            element.opacity(Track(0).spring(to: 1, over: .seconds(8))).opacity(0.5)
        }
        let values = Self.css { both($0) }.matches(of: /opacity:([0-9.]+)/).compactMap { Double($0.output.1) }
        #expect(values.max() == 0.5 && values.contains { 0 < $0 && $0 < 0.5 })
    }

    @Test func motionsAddUp() {
        #expect(Self.css { $0.offset(x: 10).scale(2).offset(y: 5) }.contains("translate:10px 5px"))
        #expect(Self.css { $0.rotation(.degrees(90)).scale(2).rotation(.degrees(5)) }.contains("rotate:95deg"))
        #expect(Self.css { $0.scale(2).scale(3) }.contains("scale:6}"))
        #expect(Self.css { $0.opacity(0.5).opacity(0.5) }.contains("opacity:0.25"))
        #expect(Self.css { $0 }.contains("animation-name:none"))
    }

    /// Each keeps its own moments and curves, however the others move.
    @Test func eachMotionKeepsItsOwnCurve() {
        let css = Self.css {
            $0.scale(Track(1).slowInOut(to: 2, over: .seconds(8)))
                .rotation(Track(Angle.zero).slowIn(to: .degrees(90), over: .seconds(4))).offset(x: 3).scale(2)
        }
        #expect(css.contains("0%{scale:2;animation-timing-function:cubic-bezier("))
        #expect(css.contains("0%{rotate:0deg;animation-timing-function:cubic-bezier("))
        #expect(css.contains("50%{rotate:90deg}") && css.ranges(of: "%{").count < 10)
    }

    @Test func itPlaysAsADrawingDoes() {
        #expect(Self.css(playing: .once) { $0.arrives() }.contains("{animation:8s linear both;"))
        #expect(
            Self.css(playing: .scrolling(ScrollSection("intro"))) { $0.arrives() }
                .contains("animation-timeline:--intro;animation-range:contain 0% contain 100%;animation-name:"))
    }
}

struct OffsetTests {
    static func center(_ element: some Element, at moment: Moment = .start) -> Point? {
        let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(1)) { element }
        let picture = Composition(scene, measure: CompositionTests.measure).picture(at: moment)
        return picture.items.all.compactMap { if case .rectangle(let rectangle) = $0 { rectangle.center } else { nil } }
            .first
    }

    /// From wherever it is: in the middle, at a point, and moved again.
    @Test func anOffsetIsFromWhereItIs() {
        let dot = Circle().size(Size(width: 20, height: 20)).fill(.white)
        #expect(Self.center(dot.offset(x: 10, y: 5)) == Point(x: 510, y: 255))
        #expect(Self.center(dot.at(Point(x: 100, y: 100)).offset(x: 10)) == Point(x: 110, y: 100))
        #expect(Self.center(dot.offset(x: 10).at(Point(x: 100, y: 100))) == Point(x: 110, y: 100))
        #expect(Self.center(dot.offset(x: 10).offset(y: 5)) == Point(x: 510, y: 255))
        #expect(Self.center(dot.at(Point(x: 100, y: 100)).scale(2).opacity(0.5).offset(x: 10)) == Point(x: 110, y: 100))
        let across = Track(Point(x: 100, y: 100)).linear(to: Point(x: 200, y: 100), over: .seconds(1))
        let down = Track(Point.zero).linear(to: Point(x: 0, y: 40), over: .seconds(1))
        let half = Moment.start + .milliseconds(500)
        #expect(Self.center(dot.at(across).offset(x: 10), at: half) == Point(x: 160, y: 100))
        #expect(Self.center(dot.at(Point(x: 100, y: 100)).offset(down), at: half) == Point(x: 100, y: 120))
        #expect(Self.center(dot.at(across).offset(down), at: half) == Point(x: 150, y: 120))
        // However many of them move, each is only one more to add.
        let steps = (1...10).reduce(Track(Point.zero)) {
            $0.linear(to: Point(x: Double($1), y: 0), over: .milliseconds(100))
        }
        let all = (1...8).reduce(dot.at(across).offset(x: 0)) { element, _ in element.offset(steps) }
        #expect(Self.center(all, at: half).map { abs($0.x - 190) < 1e-9 } == true)
        // Scaled and turned around where it is by then, both its moves as they were.
        #expect(
            Self.center(dot.at(across).offset(down).scale(2).rotation(.degrees(90)), at: half)
                == Point(x: 150, y: 120))
    }

    /// A place made from several that move refers to what any of them does, however many there are.
    @Test func aPlaceMadeFromManyRefersToWhatTheyDo() {
        func swaps(_ step: Int64) -> Animated<Double> {
            .track((1...10).reduce(Track(0)) { $0.linear(to: Double($1 % 2), over: .milliseconds(100 + step)) })
        }
        let places = (0..<9).reduce(Animated.constant(Placement.place(of: "left"))) { place, step in
            .combine(place, swaps(Int64(step))) { .between($0, .place(of: "right"), $1) }
        }
        let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(2)) {
            let dot = Circle().size(Size(width: 20, height: 20)).fill(.white)
            dot.at(places)
            dot.named("left").at(Point(x: 100, y: 100))
            dot.named("right").at(Point(x: 300, y: 100))
        }
        let composition = Composition(scene, measure: CompositionTests.measure)
        for moment in stride(from: 0, through: 2, by: 0.05) {
            let picture = composition.picture(at: .start + .seconds(moment))
            let left = (0..<9).reduce(1.0) { $0 * (1 - swaps(Int64($1)).value(at: .start + .seconds(moment), .none)) }
            let first = picture.items.all.compactMap {
                if case .rectangle(let rectangle) = $0 { rectangle.center } else { nil }
            }.first
            #expect(first.map { abs($0.x - (300 - 200 * left)) < 1e-6 } == true)
        }
    }

    /// A function's place is where it says at each moment, whether or not it tells when it comes to refer to another.
    @Test func aPlaceIsLookedUpWhenItsRead() {
        #expect(OffsetTests.jumping(moments: [.start + .milliseconds(500)]) == Point(x: 300, y: 100))
        #expect(OffsetTests.jumping(moments: []) == Point(x: 300, y: 100))
    }

    static func jumping(moments: [Moment]) -> Point? {
        let place = Animated<Placement>.function(moments: moments) { moment, _ in
            moment < .start + .milliseconds(500) ? .point(x: 0, y: 0) : .place(of: "right")
        }
        let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(2)) {
            let dot = Circle().size(Size(width: 20, height: 20)).fill(.white)
            dot.at(place)
            dot.named("right").at(Point(x: 300, y: 100))
        }
        let picture = Composition(scene, measure: CompositionTests.measure).picture(at: .start + .seconds(1))
        return picture.items.all.compactMap { if case .rectangle(let rectangle) = $0 { rectangle.center } else { nil } }
            .first
    }
}
