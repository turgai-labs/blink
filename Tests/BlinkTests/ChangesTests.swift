import Blink
import Testing

@testable import BlinkLayout
@testable import BlinkWeb

/// Where courses change, and that what's sampled keeps it.
struct ChangesTests {
    static var keying: Keying { Keying(length: .seconds(4), sampling: 30, inputs: .none) }
    static func ms(_ count: Int64) -> Moment { .start + .milliseconds(count) }

    /// On for 10 ms, between two samples, which are 33 ms apart.
    static var blink: Animated<Double> {
        .function(jumps: [ms(1010), ms(1020)]) { moment, _ in
            !(moment < ms(1010)) && moment < ms(1020) ? 1 : 0
        }
    }
    static func window(from start: Moment = .start, _ pace: Run.Pace = .rate(1), loop: Length? = nil) -> Run.Window {
        Run.Window(start: start, end: .withHolder, pace: pace, loop: loop)
    }
    /// When keys go up from 0 to 1 and down again, each in a step too short to see.
    static func steps(_ keys: Keys<Double>) -> [Int] {
        zip(keys.values, keys.values.dropFirst()).enumerated().compactMap { index, pair in
            guard pair.0 != pair.1 else { return nil }
            let (from, to) = (keys.moments[index], keys.moments[index + 1])
            #expect(to.since(from) < .milliseconds(1))
            return Int((to.seconds * 1000).rounded())
        }
    }

    @Test func anEventBetweenSamplesIsKept() {
        #expect(Self.steps(Self.keying.keys(Self.blink, timing: .scene)) == [1010, 1020])
    }

    /// Wherever its layer's time takes it: started later, twice as fast, in both, run back, and each time round.
    @Test func anEventIsKeptOnAnyTime() {
        func steps(_ windows: Run.Window...) -> [Int] {
            Self.steps(Self.keying.keys(Self.blink, timing: windows.reduce(.scene) { $0.inside($1) }))
        }
        #expect(steps(Self.window(from: Self.ms(500))) == [1510, 1520])
        #expect(steps(Self.window(.rate(2))) == [505, 510])
        #expect(steps(Self.window(from: Self.ms(500)), Self.window(from: Self.ms(100), .rate(2))) == [1105, 1110])
        #expect(steps(Self.window(loop: .milliseconds(1500))) == [1010, 1020, 2510, 2520])
        let back = Animated<Moment>.track(Track(Self.ms(2000)).linear(to: .start, over: .seconds(2)))
        #expect(steps(Self.window(.course(back))) == [980, 990])
        // Run back past its first moment, it goes round: at 0.48 s its time is -0.48 s, 1.02 s into a round.
        let under = Animated<Moment>.track(
            Track(.start).linear(to: Moment(sinceStart: .seconds(-4)), over: .seconds(4)))
        #expect(steps(Self.window(.course(under), loop: .milliseconds(1500))) == [480, 490, 1980, 1990, 3480, 3490])
    }

    /// Several at one moment, at the start and as the scene ends.
    @Test func eventsMeetAtAMomentAndAtTheEnds() {
        let end = Self.keying.end
        let starts = Animated<Double>.constant(5).switching(at: .start, to: .constant(0))
        let ends = Animated<Double>.constant(0).switching(at: end, to: .constant(1))
        let twice = Animated<Double>.combine(Self.blink, Self.blink) { min($0, $1) }
        #expect(Self.steps(Self.keying.keys(starts, timing: .scene)) == [])
        #expect(Self.steps(Self.keying.keys(ends, timing: .scene)) == [4000])
        let keys = Self.keying.keys(twice, timing: .scene)
        #expect(Self.steps(keys) == [1010, 1020])
        #expect(zip(keys.moments, keys.moments.dropFirst()).allSatisfy { $0 < $1 })
    }

    /// A turn gets a key; only a jump gets one before it, and a hold that keeps its value isn't one.
    @Test func onlyAJumpNeedsAKeyBefore() {
        func added(_ track: Track<Double>) -> Int {
            Self.keying.keys(Animated.track(track).map { $0 * $0 }, timing: .scene).moments.count - 121
        }
        #expect(added(Track(0).linear(to: 1, over: .milliseconds(1010))) == 1)
        #expect(added(Track(0).hold(for: .milliseconds(1010)).linear(to: 1, over: .milliseconds(1000))) == 2)
        #expect(added(Track(0).move(to: 1, over: .milliseconds(1010), .hold)) == 2)
        #expect(added(Track(0).linear(to: 1, over: .seconds(1))) == 0)
    }

    /// What follows another element is drawn where it is through the other's short move.
    @Test func whatFollowsKeepsWhatItFollowsDoes() {
        let hops = Track(Point(x: 100, y: 100)).move(to: Point(x: 300, y: 100), over: .milliseconds(1010), .hold)
            .move(to: Point(x: 100, y: 100), over: .milliseconds(10), .hold)
        let scene = Scene(size: Size(width: 400, height: 200), length: .seconds(4)) {
            let dot = Circle().size(Size(width: 20, height: 20)).fill(.white)
            Run(from: Self.ms(500)) { dot.named("lead").at(hops) }
            dot.at(.place(of: "lead") + .offset(y: 40))
        }
        let follower = Composition(scene, measure: CompositionTests.measure).layers[1]
        guard case .following(let followed) = follower.position.storage else {
            Issue.record("it doesn't follow")
            return
        }
        let across = Self.keying.keys(followed.map(\.x).onScene(.none), timing: .scene)
        // The run is a layer 20 wide in the middle of the scene, and the points are in its space.
        #expect(Set(across.values) == [290, 490])
        #expect(
            followed.onScene(.none).changes.jumps.contains(Self.ms(1510))
                && followed.onScene(.none).changes.jumps.contains(Self.ms(1520)))
    }

    /// However long the scene, an event's keys are written at times of their own.
    @Test func aShortEventIsWrittenInALongScene() throws {
        let scene = Scene(size: Size(width: 100, height: 100), length: .seconds(300)) {
            Circle().size(Size(width: 20, height: 20)).fill(.white).opacity(
                Self.blink.mapLinearly { Opacity(clamping: $0) })
        }
        let page = SVGRenderer.drawing(of: Composition(scene, measure: CompositionTests.measure))
        let opacity = try #require(
            page.matches(of: /<animate attributeName="opacity" values="([^"]*)" keyTimes="([^"]*)"/).first)
        let (values, times) = (
            opacity.1.split(separator: ";"), opacity.2.split(separator: ";").compactMap { Double($0) }
        )
        #expect(values.count == times.count && zip(times, times.dropFirst()).allSatisfy { $0 < $1 })
        let shown = zip(times, values).filter { $0.1 == "1" }.map(\.0)
        let (first, last) = try (#require(shown.first), #require(shown.last))
        #expect(shown.count == 2 && abs((last - first) * 300 - 0.0099) < 0.0002)
    }

    /// A glass in a run that comes and goes between two samples, still has its map.
    @Test func aGlassShownBetweenSamplesIsDrawn() {
        func maps(from start: Moment) -> Int {
            let scene = Scene(size: Size(width: 200, height: 200), length: .seconds(1)) {
                Rectangle().fill(.white)
                Run(from: start, end: .after(.milliseconds(10))) {
                    Circle().size(Size(width: 80, height: 80)).glass()
                }
            }
            let page = SVGRenderer.drawing(of: Composition(scene, measure: CompositionTests.measure), sampling: 30)
            return page.matches(of: /<feImage/).count
        }
        let (on, between) = (maps(from: .start), maps(from: Self.ms(510)))
        #expect(on > 0 && between == on)
    }

    /// A type that says nothing of its limits is worked out at each moment, as its own limits have it.
    @Test func aTypeOfYourOwnIsNeverAssumedToHaveNoLimits() {
        struct Level: Interpolatable {
            let value: Double
            static func interpolate(_ from: Level, _ to: Level, _ progress: Double) -> Level {
                Level(value: min(1, from.value + (to.value - from.value) * progress))
            }
        }
        let sprung = Track(Level(value: 0)).spring(to: Level(value: 1), over: .seconds(1))
        let halved = Animated.track(sprung).mapLinearly { $0.value / 2 }
        if case .track = halved { Issue.record("its limit is lost") }
        #expect((0...100).allSatisfy { halved.value(at: Self.ms(Int64($0) * 10), .none) <= 0.5 })
    }

    /// A bent or smooth move is made of in-betweens too: a type that says nothing of its own is never assumed to keep
    /// them, and one that does, or whose limits all of it stays in, keeps its track.
    @Test func aBentMoveAsksItsTypeToo() {
        struct Step: Interpolatable {
            let value: Double
            static func interpolate(_ from: Step, _ to: Step, _ progress: Double) -> Step {
                Step(value: (from.value + (to.value - from.value) * progress).rounded())
            }
        }
        let bent = Track(Step(value: 0)).move(to: Step(value: 10), through: Step(value: 4), over: .seconds(1))
        let smooth = Track(Step(value: 0)).smooth(through: [
            .init(Step(value: 4), after: .seconds(0.5)), .init(Step(value: 10), after: .seconds(0.5)),
        ])
        for track in [bent, smooth] {
            let halved = Animated.track(track).mapLinearly { $0.value / 2 }
            if case .track = halved { Issue.record("its rounding is lost") }
            #expect(
                (0...100).allSatisfy {
                    halved.value(at: Self.ms(Int64($0) * 10), .none) == track.value(at: Self.ms(Int64($0) * 10)).value
                        / 2
                })
        }
        func isTrack<Value>(_ animated: Animated<Value>) -> Bool { if case .track = animated { true } else { false } }
        let number = Track(0.0).move(to: 1, through: 3, over: .seconds(1), .spring(0.3))
        #expect(isTrack(Animated.track(number).mapLinearly { $0 * 2 }))
        let fade = Track(Opacity(clamping: 0)).move(to: Opacity(clamping: 0), through: .solid, over: .seconds(1))
        #expect(isTrack(Animated.track(fade).mapLinearly { $0.value * 2 }))
        let sprung = Track(Opacity(clamping: 0)).move(
            to: Opacity(clamping: 0), through: .solid, over: .seconds(1), .spring(0.3))
        #expect(!isTrack(Animated.track(sprung).mapLinearly { $0.value * 2 }))
    }

    /// Where a curve of Blink's own turns is known, however fast it swings: between two turns it goes one way.
    @Test func aCurveTurnsWhereItSays() throws {
        let back = try #require(Bezier(0.3, -0.6, 0.6, 1.8))
        for (curve, count) in [
            (Curve.linear, 0), (.slowInOut, 0), (.hold, 0), (.bezier(back), 2), (.spring(0.95), 43), (.spring(0.0), 0),
        ] {
            let turns = try #require(curve.turns)
            #expect(turns.count == count)
            let ends = [0] + turns + [1]
            for (from, to) in zip(ends, ends.dropFirst()) {
                let values = (0...50).map { curve.progress(from + (to - from) * Double($0) / 50) }.dropLast()
                let steps = zip(values, values.dropFirst()).map { $1 - $0 }
                #expect(steps.allSatisfy { $0 > -1e-9 } || steps.allSatisfy { $0 < 1e-9 })
            }
        }
        #expect(Curve.function("own") { $0 }.turns == nil)
    }

    /// So a pace that swings through an event many times meets it each time.
    @Test func aSwingingPaceMeetsAnEventEachTime() {
        let pace = Track(Moment.start).move(to: Self.ms(1000), over: .seconds(4), .spring(0.95))
        let jump = Self.ms(1100)
        let step = Animated<Double>.constant(0).switching(at: jump, to: .constant(1))
        let timing = Timing.scene.inside(Self.window(.course(.track(pace))))
        var crossings = 0
        var isPast = false
        for tick in 0...40_000 {
            let past = !(timing.own(.start + .microseconds(Int64(tick) * 100), .none) < jump)
            if past != isPast { (crossings, isPast) = (crossings + 1, past) }
        }
        #expect(crossings > 10)
        #expect(Self.steps(Self.keying.keys(step, timing: timing)).count == crossings)
    }

    /// Moments put together are in order, each once, whatever order they're given in.
    @Test func momentsAreKeptInOrder() {
        let (a, b) = (
            Changes(moments: [3, 1, 2, 3].map(Self.ms), jumps: [5, 1].map(Self.ms)),
            Changes(moments: [2, 4].map(Self.ms), jumps: [4, 6].map(Self.ms))
        )
        #expect(a.moments == [1, 2, 3, 5].map(Self.ms) && a.jumps == [1, 5].map(Self.ms))
        let both = a.union(b)
        #expect(both.moments == [1, 2, 3, 4, 5, 6].map(Self.ms) && both.jumps == [1, 4, 5, 6].map(Self.ms))
        #expect(Changes.union([b, a, .none]) == both && b.union(a) == both)
        #expect(a.advanced(by: .milliseconds(10)).moments == [11, 12, 13, 15].map(Self.ms))
    }
}
