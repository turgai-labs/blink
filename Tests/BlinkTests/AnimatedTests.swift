import Blink
import Testing

/// An animated value is a value over time, and an applicative functor: its laws hold at every moment, `map` is exact,
/// values combine into values, and time, steps and blends are values too.
struct AnimatedTests {
    static var moments: [Moment] { [0, 0.25, 0.5, 0.75, 1, 1.5, 2.5].map { Moment.seconds($0) } }
    static var speed: InputKey<Double> { InputKey("speed", fallback: 3.0) }
    static var given: Inputs { Inputs.none.with(speed, 7) }

    /// One of each kind: a constant, a track, an input and a function of time and inputs.
    static var kinds: [Animated<Double>] {
        [
            .constant(2),
            .track(Track(0).move(to: 1, over: .seconds(1), .slowInOut).move(to: -1, over: .seconds(1), .spring(0.4))),
            .input(speed),
            .function { moment, inputs in moment.seconds * inputs[speed] },
        ]
    }

    static func same(_ a: Animated<Double>, _ b: Animated<Double>) -> Bool {
        moments.allSatisfy { abs(a.value(at: $0, given) - b.value(at: $0, given)) < 1e-12 }
    }

    @Test func mappingNothingChangesNothing() {
        for value in Self.kinds { #expect(Self.same(value.map { $0 }, value)) }
    }

    @Test func twoMapsAreOneMapOfBoth() {
        let (f, g): ((Double) -> Double, (Double) -> Double) = ({ $0 * $0 }, { 1 - $0 })
        for value in Self.kinds { #expect(Self.same(value.map(f).map(g), value.map { g(f($0)) })) }
    }

    /// A transform that bends is applied to the value at each moment, not to the track's keyframes: halfway along a
    /// straight move from 0 to 1, the square is a quarter.
    @Test func mapIsExactBetweenKeyframes() {
        let track = Animated<Double>.track(Track(0).move(to: 1, over: .seconds(1), .linear))
        #expect(abs(track.map { $0 * $0 }.value(at: .seconds(0.5), .none) - 0.25) < 1e-12)
    }

    /// A transform that keeps in-betweens in between leaves a track a track, which an output can write as keyframes,
    /// and means what `map` means.
    @Test func mappingLinearlyKeepsATrack() {
        let track = Self.kinds[1]
        let doubled = track.mapLinearly { 2 * $0 + 1 }
        guard case .track = doubled else {
            Issue.record("not a track")
            return
        }
        #expect(Self.same(doubled, track.map { 2 * $0 + 1 }))
    }

    /// A spring past an opacity of 1 is stopped there before it's halved, not after; one that isn't stopped, or a curve
    /// that stays between its ends, keeps its track.
    @Test func aLimitStopsAValueBeforeItsTransformed() {
        func halved(_ track: Track<Opacity>) -> Animated<Opacity> {
            Animated.track(track).mapLinearly { Opacity(clamping: $0.value / 2) }
        }
        func isTrack<Value>(_ value: Animated<Value>) -> Bool { if case .track = value { true } else { false } }
        let sprung = Track<Opacity>(0).spring(to: 1, over: .seconds(1))
        #expect(!isTrack(halved(sprung)))
        for moment in stride(from: 0, through: 1, by: 0.01).map({ Moment.start + .seconds($0) }) {
            #expect(abs(halved(sprung).value(at: moment, .none).value - sprung.value(at: moment).value / 2) < 1e-12)
        }
        #expect(isTrack(halved(Track<Opacity>(0).slowInOut(to: 1, over: .seconds(1)))))
        #expect(isTrack(halved(Track<Opacity>(0).spring(to: 0.5, over: .seconds(1)))))
        #expect(!isTrack(halved(Track<Opacity>(0).move(to: 1, over: .seconds(1), .function("own") { $0 }))))
        let grows = Animated.track(Track(Distance(clamping: 0)).spring(to: 100, over: .seconds(1)))
        let shrinks = Animated.track(Track(Distance(clamping: 100)).spring(to: 0, over: .seconds(1)))
        #expect(isTrack(grows.mapLinearly { $0.points }) && !isTrack(shrinks.mapLinearly { $0.points }))
    }

    @Test func constantsCombineIntoAConstant() {
        let sum = Animated<Double>.combine(Animated<Double>.constant(2), Animated<Double>.constant(3)) { $0 + $1 }
        guard case .constant(5) = sum else {
            Issue.record("\(sum) isn't the constant 5")
            return
        }
    }

    /// Combining with a constant is mapping, and the frame's inputs reach every value a combination is made of.
    @Test func combiningIsMappingAndInputsReachEveryPart() {
        for value in Self.kinds {
            #expect(Self.same(.combine(.constant(10), value) { $0 - $1 }, value.map { 10 - $0 }))
        }
        let both = Animated<Double>.combine(Self.kinds[2], Self.kinds[3]) { $0 + $1 }
        #expect(both.value(at: .seconds(2), Self.given) == 7 + 2 * 7)
        let three = Animated<Double>.combine(Self.kinds[0], Self.kinds[1], Self.kinds[2]) { $0 * $1 + $2 }
        #expect(
            Self.same(
                three, .function { moment, inputs in 2 * Self.kinds[1].value(at: moment, inputs) + inputs[Self.speed] })
        )
    }

    /// A delayed track is still a track, holding its first value until it starts.
    @Test func aDelayedValueStartsLater() {
        let track = Self.kinds[1]
        let later = track.delayed(by: .seconds(0.5))
        guard case .track = later else {
            Issue.record("not a track")
            return
        }
        #expect(later.value(at: .seconds(0.25), .none) == 0)
        #expect(abs(later.value(at: .seconds(1.25), .none) - track.value(at: .seconds(0.75), .none)) < 1e-12)
        let function = Self.kinds[3].delayed(by: .seconds(0.5))
        #expect(function.value(at: .seconds(0.25), Self.given) == 0)
        #expect(function.value(at: .seconds(1.5), Self.given) == 7)
    }

    /// A step: one course until a moment, the other's from then; its moments say where.
    @Test func aSwitchHandsOverAtItsMoment() {
        let stepped = Self.kinds[0].switching(at: .seconds(1), to: Self.kinds[1])
        #expect(stepped.value(at: .seconds(0.5), .none) == 2)
        #expect(stepped.value(at: .seconds(1.5), .none) == Self.kinds[1].value(at: .seconds(1.5), .none))
        #expect(stepped.changes.moments.contains(.seconds(1)))
    }

    /// A blend is all of one at 0 and all of the other at 1; between constants, along a track, it's still a track.
    @Test func aBlendCrossesFromOneToTheOther() {
        let progress = Animated<Double>.track(Track(0).move(to: 1, over: .seconds(1), .slowInOut))
        let crossing = Animated<Double>.constant(10).blending(to: .constant(20), by: progress)
        guard case .track = crossing else {
            Issue.record("not a track")
            return
        }
        #expect(crossing.value(at: .start, .none) == 10)
        #expect(crossing.value(at: .seconds(1), .none) == 20)
        let moving = Self.kinds[3].blending(to: Self.kinds[2], by: progress)
        #expect(moving.value(at: .start, Self.given) == 0)
        #expect(moving.value(at: .seconds(2), Self.given) == 7)
    }

    /// A curve of one's own moves a track as it says, and is known by its name.
    @Test func aCurveOfOnesOwn() {
        let squared = Curve.function("squared") { $0 * $0 }
        let track = Animated<Double>.track(Track(0).move(to: 1, over: .seconds(1), squared))
        #expect(abs(track.value(at: .seconds(0.5), .none) - 0.25) < 1e-12)
        #expect(squared == Curve.function("squared") { $0 })
        #expect(squared != Curve.function("cubed") { $0 * $0 * $0 })
    }
}
