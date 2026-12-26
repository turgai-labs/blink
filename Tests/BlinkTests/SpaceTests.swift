import Blink
import Testing

@_spi(Reading) @testable import BlinkLayout
@testable import BlinkWeb

/// Where elements placed by others are, at each moment.
struct SpaceTests {
    static func ms(_ count: Int64) -> Moment { .start + .milliseconds(count) }
    static var which: InputKey<Double> { InputKey("which", fallback: 0) }
    static var dot: some Element { Circle().size(Size(width: 20, height: 20)).fill(.white) }

    static func composition(@ElementBuilder _ elements: () -> Elements) -> Composition {
        Composition(
            Scene(size: Size(width: 1000, height: 500), length: .seconds(4), elements),
            measure: CompositionTests.measure)
    }
    static func centers(_ composition: Composition, at moment: Moment, _ inputs: Inputs = .none) -> [Point] {
        composition.picture(at: moment, inputs).items.all.compactMap {
            if case .rectangle(let rectangle) = $0 { rectangle.center } else { nil }
        }
    }
    static func isNear(_ a: Point, _ b: Point) -> Bool { abs(a.x - b.x) < 1e-6 && abs(a.y - b.y) < 1e-6 }

    /// Two that follow each other in turn aren't placed by each other at any one moment.
    @Test func whatFollowsInTurnIsNoCycle() {
        let still = Placement.point(x: 100, y: 100)
        func follows(_ name: String, _ isNow: @escaping (Moment) -> Bool) -> Animated<Placement> {
            .function { moment, _ in isNow(moment) ? .place(of: name) + .offset(x: 50) : still }
        }
        let scene = Self.composition {
            Self.dot.at(follows("b") { $0 < Self.ms(1000) }).named("a")
            Self.dot.at(follows("a") { !($0 < Self.ms(1000)) }).named("b")
        }
        #expect(Self.centers(scene, at: Self.ms(500)) == [Point(x: 150, y: 100), Point(x: 100, y: 100)])
        #expect(Self.centers(scene, at: Self.ms(2000)) == [Point(x: 100, y: 100), Point(x: 150, y: 100)])
    }

    /// Which one is followed can be an input's to say, and what's followed can be an input's too.
    @Test func anInputSaysWhatsFollowed() {
        let chosen = Animated<Placement>.function { _, inputs in
            inputs[Self.which] < 1 ? .place(of: "left") : .place(of: "right")
        }
        let scene = Self.composition {
            Self.dot.at(chosen)
            Self.dot.named("left").at(Point(x: 100, y: 100))
            Self.dot.named("right").at(
                Animated<Placement>.function { _, inputs in .point(x: 300 * inputs[Self.which], y: 100) })
        }
        #expect(Self.centers(scene, at: .start).first == Point(x: 100, y: 100))
        for value in [1.0, 2.0] {
            let inputs = Inputs.none.with(Self.which, value)
            #expect(Self.centers(scene, at: .start, inputs).first == Point(x: 300 * value, y: 100))
        }
    }

    /// A placement that is an input's is only ever where that says, as is what it falls back to: neither is looked up
    /// before it's read, so a fallback nothing's named by is no trouble while the input's given.
    @Test func aPlacementCanBeAnInput() {
        for fallback in [Placement.place(of: "nothing"), .place(of: "words", character: 99), .place(of: "left")] {
            let place = InputKey<Placement>("place", fallback: fallback)
            let scene = Self.composition {
                Self.dot.at(Animated<Placement>.input(place)).named("chosen")
                Self.dot.named("left").at(Point(x: 100, y: 100))
                Self.dot.at(.place(of: "chosen") + .offset(y: 40))
            }
            let inputs = Inputs.none.with(place, .place(of: "left") + .offset(x: 5))
            #expect(Self.centers(scene, at: .start, inputs) == [(105, 100), (100, 100), (105, 140)].map(Point.init))
            let page = SVGRenderer.drawing(of: scene, inputs: inputs)
            // Each from its corner, half its size from its middle.
            #expect(page.contains("95,90") && page.contains("95,130"))
        }
        let place = InputKey<Placement>("place", fallback: .place(of: "left"))
        let scene = Self.composition {
            Self.dot.at(Animated<Placement>.input(place))
            Self.dot.named("left").at(Point(x: 100, y: 100))
        }
        #expect(Self.centers(scene, at: .start).first == Point(x: 100, y: 100))
    }

    /// A picture works out what its layers share once, and each is where it is read alone.
    @Test func aPictureAndItsLayersReadAloneAgree() {
        let across = Track(Point(x: 100, y: 100)).linear(to: Point(x: 500, y: 300), over: .seconds(3))
        let scene = Self.composition {
            for index in (1..<20).reversed() {
                Self.dot.at(.place(of: "\(index - 1)") + .offset(x: 3)).named("\(index)")
            }
            Self.dot.at(across).named("0")
            Run(from: Self.ms(500)) { Self.dot.at(.place(of: "7")) }
        }
        for moment in stride(from: Int64(0), through: 4000, by: 500).map(Self.ms) {
            let alone = scene.layers.prefix(20).map { $0.position.value(own: moment, scene: moment, .none) }
            #expect(Array(Self.centers(scene, at: moment).prefix(20)) == alone)
        }
    }

    /// What a transform drops is never looked up: not even a name nothing has.
    @Test func whatIsDroppedIsNeverRead() {
        let nowhere = Animated<Placement>.function { _, _ in .place(of: "nothing") }
        let scene = Self.composition { Self.dot.at(nowhere.map { _ in .point(x: 40, y: 50) }) }
        #expect(Self.centers(scene, at: Self.ms(500)) == [Point(x: 40, y: 50)])
    }

    /// A track and a function that reads it are the same places, whatever they refer to and whatever holds them,
    /// moving or still.
    @Test(arguments: [false, true]) func aTrackAndAFunctionOfItAreTheSame(isMoving: Bool) {
        let turn: Animated<Angle> =
            isMoving ? .track(Track(.degrees(10)).linear(to: .degrees(80), over: .seconds(3))) : .constant(.degrees(30))
        let places: [Placement] = [
            .place(of: "lead"), .place(of: "lead", at: .topLeading) + .offset(widths: 1, heights: 0.5),
            .place(of: "words", character: 2, at: .bottom), .scene(x: 300, y: 200), .inLayout + .offset(x: 7),
            .between(.scene(x: 10, y: 20), .place(of: "lead"), 0.3) + .scene(x: 1, y: 2),
        ]
        for (from, to) in zip(places, places.dropFirst()) {
            let track = Animated<Placement>.track(
                Track(from).move(to: to, through: .scene(x: 5, y: 5), over: .seconds(3)))
            let scene = Self.composition {
                Text("words").named("words").at(Point(x: 200, y: 400))
                Stack(.horizontal) {
                    Self.dot.named("lead")
                    Self.dot
                }.rotation(turn).scale(1.5).at(Point(x: 500, y: 200))
                Run(from: Self.ms(500)) {
                    Stack(.layered) {
                        Self.dot.at(track)
                        Self.dot.at(Animated<Placement>.function { track.value(at: $0, $1) })
                    }.scale(0.7).rotation(turn)
                }
            }
            for moment in stride(from: Int64(500), through: 4000, by: 250) {
                let centers = Self.centers(scene, at: Self.ms(moment))
                #expect(centers.count == 4 && Self.isNear(centers[2], centers[3]), "\(from) at \(moment)")
            }
        }
    }

    /// What only refers to things that hold still is on its own time, a track still a track.
    @Test func aTrackToStillPlacesStaysATrack() {
        let scene = Self.composition {
            Self.dot.at(Track(Placement.place(of: "lead")).linear(to: .scene(x: 0, y: 0), over: .seconds(1)))
            Self.dot.named("lead").at(Point(x: 100, y: 100))
        }
        guard case .own(.track(let track)) = scene.layers[0].position.storage else {
            Issue.record("its track is lost")
            return
        }
        #expect(track.start == Point(x: 100, y: 100) && track.end == .zero)
    }

    /// Each of a chain is worked out from two that come to the same one, and so on: where it is stays right, and
    /// working it out doesn't double at each.
    @Test func whatManyFollowIsShared() {
        let moving = Track(Point(x: 100, y: 100)).linear(to: Point(x: 500, y: 100), over: .seconds(4))
        func between(_ index: Int) -> Placement {
            .between(.place(of: "\(index - 1)"), .place(of: "\(index - 2)")) + .offset(y: 1)
        }
        let scene = Self.composition {
            Self.dot.at(moving).named("0")
            Self.dot.at(moving).named("1")
            for index in 2..<60 { Self.dot.at(between(index)).named("\(index)") }
        }
        let centers = Self.centers(scene, at: Self.ms(2000))
        #expect(centers.count == 60 && centers.allSatisfy { abs($0.x - 300) < 1e-6 })
    }

    /// One that starts later is read as at its start until then, by what follows it and what follows that.
    @Test func whatStartsLaterIsFollowedAsAtItsStart() {
        let across = Track(Point(x: 100, y: 100)).linear(to: Point(x: 300, y: 100), over: .seconds(1))
        let scene = Self.composition {
            Self.dot.at(across).named("lead")
            Run(from: Self.ms(500)) { Self.dot.at(.place(of: "lead")).named("later") }
            Self.dot.at(.place(of: "lead"))
            Self.dot.at(.place(of: "later"))
        }
        #expect(Self.centers(scene, at: Self.ms(250)) == [150, 150, 200].map { Point(x: $0, y: 100) })
        #expect(Self.centers(scene, at: Self.ms(750)) == [250, 250, 250, 250].map { Point(x: $0, y: 100) })
    }

    #if os(macOS) || os(Linux)
        /// What's placed by itself at one moment stops there, saying what's placed by what.
        @Test func aCycleStopsWhereItIs() async throws {
            let result = try await #require(
                processExitsWith: .failure, observing: [\.standardErrorContent]
            ) {
                let scene = SpaceTests.composition {
                    SpaceTests.dot.named("a").at(
                        Animated<Placement>.function { moment, _ in
                            moment < SpaceTests.ms(1000) ? .point(x: 0, y: 0) : .place(of: "b")
                        })
                    SpaceTests.dot.at(.place(of: "a")).named("b")
                }
                precondition(SpaceTests.centers(scene, at: SpaceTests.ms(500)).count == 2)
                _ = SpaceTests.centers(scene, at: SpaceTests.ms(1500))
            }
            let said = String(decoding: result.standardErrorContent, as: UTF8.self)
            // At half a second it's drawn, as there's no cycle yet.
            #expect(said.contains("placed relative to where it is itself, at 1.5 s"))
        }
    #endif
}
