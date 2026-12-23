import Blink
import BlinkLayout
import Elementary
import Testing

@testable import BlinkWeb

/// A chat's reply: it rises as it fades in, stays, and fades out.
extension Element {
    fileprivate func arrives() -> some Element {
        offset(
            Track(Point(x: 0, y: 8)).hold(for: .milliseconds(2560)).linear(to: .zero, over: .milliseconds(480))
        )
        .opacity(
            Track(0).hold(for: .milliseconds(2560)).linear(to: 1, over: .milliseconds(480))
                .hold(for: .milliseconds(4320)).linear(to: 0, over: .milliseconds(640)))
    }
}

struct PageElementTests {
    static func css(
        playing: SVGRenderer.Playing = .loop, _ change: (PageElement) -> some Element
    ) -> String {
        PageAnimation(of: change(PageElement()), over: .seconds(8), playing: playing).css
    }

    @Test func anElementOfAPageMovesByAScenesModifiers() {
        let page = p(.class("bubble")) { "Hello" }.animated(over: .seconds(8), playing: .loop) { $0.arrives() }.render()
        #expect(page.hasPrefix("<p class=\"bubble blink-") && page.contains(">Hello</p><style>:where(.blink-"))
        #expect(page.contains("{animation:8s linear infinite both;animation-name:blink-"))
        #expect(
            page.contains(
                "{0%{transform:translate(0px,8px)}32%{transform:translate(0px,8px)}38%{transform:translate(0px,0px)}"))
        #expect(page.contains("{0%{opacity:0}32%{opacity:0}38%{opacity:1}92%{opacity:1}100%{opacity:0}}"))
    }

    /// The same modifiers do the same to something a scene draws.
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

    @Test func modifiersApplyInOrder() {
        #expect(Self.css { $0.scale(2).offset(x: 10) }.contains("transform:translate(10px,0px) scale(2)}"))
        #expect(
            Self.css { $0.rotation(.degrees(90)).scale(2).rotation(.degrees(5)) }.contains(
                "rotate(5deg) scale(2) rotate(90deg)"))
        #expect(Self.css { $0.opacity(0.5).opacity(0.5) }.contains("opacity:0.25"))
    }

    /// Moves that change together keep their curves; each in its own time, they're followed moment by moment.
    @Test func movesTogetherStayExact() {
        func css(_ turning: Length) -> String {
            Self.css {
                $0.scale(Track(1).slowInOut(to: 2, over: .seconds(8)))
                    .rotation(Track(Angle.zero).slowInOut(to: .degrees(90), over: turning))
            }
        }
        #expect(css(.seconds(8)).ranges(of: "transform:").count == 2)
        #expect(css(.seconds(4)).ranges(of: "transform:").count > 100)
        #expect(css(.seconds(4)).contains("100%{transform:rotate(90deg) scale(2)}"))
    }

    @Test func itPlaysAsADrawingDoes() {
        #expect(Self.css(playing: .once) { $0.arrives() }.contains("{animation:8s linear both;"))
        #expect(
            Self.css(playing: .scrolling(ScrollSection("intro"))) { $0.arrives() }
                .contains("animation-timeline:--intro;animation-range:contain 0% contain 100%;animation-name:"))
    }

    #if os(macOS) || os(Linux)
        @Test func whatOnlyADrawingCanDoStopsThePage() async {
            await #expect(processExitsWith: .failure) { _ = PageElementTests.css { $0.blur(radius: 4) } }
            await #expect(processExitsWith: .failure) { _ = PageElementTests.css { $0.padding(4) } }
            await #expect(processExitsWith: .failure) {
                _ = PageElementTests.css { $0.background(Circle().fill(.white)) }
            }
            await #expect(processExitsWith: .failure) { _ = PageElementTests.css { $0.mask { Circle() } } }
        }
    #endif
}

struct OffsetTests {
    static func center(_ element: some Element, at moment: Moment = .start) -> Point? {
        let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(1)) { element }
        let picture = Composition(scene, measure: CompositionTests.measure).picture(at: moment)
        return picture.items.compactMap { if case .box(let box) = $0 { box.center } else { nil } }.first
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
    }
}
