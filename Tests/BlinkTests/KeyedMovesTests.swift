import Blink
import BlinkLayout
import Testing

/// A film is cut to its sound: a move starts at a cue, a cue is on a beat, and what's set once is shared.
struct KeyedMovesTests {
    static var rise: Track<Point> {
        Track(Point.zero).slowInOut(to: Point(x: 0, y: 10), at: Cue("rise", at: .seconds(2)), over: .seconds(1))
    }
    /// What's plain data is a constant anything reads.
    static let (drop, together) = (Cue("drop", at: .seconds(2)), Namespace("together"))

    @Test func aMoveFromACueHoldsUntilItAndThenMoves() {
        let track = Track(0.0).linear(to: 10, at: Cue("first", at: .seconds(1)), over: .seconds(2))
            .linear(to: 0, at: Cue("back", at: .seconds(5)), over: .seconds(1))
        let values = [0, 1, 2, 3, 4.5, 5.5, 6, 9].map { track.value(at: .seconds($0)) }
        #expect(values == [0, 0, 5, 10, 10, 5, 0, 0])
        #expect(Self.rise.value(at: .seconds(3)) == Point(x: 0, y: 10))
        #expect(Self.together == Namespace("together"))
    }

    @Test func aMoveFromACueIsTheSameAsAHoldUntilItAndAMove() {
        let cue = Cue("cue", at: .milliseconds(700))
        let keyed = Track(Scale.none).spring(to: 2, at: cue, over: .seconds(1), bounce: 0.4)
        let held = Track(Scale.none).hold(until: cue).spring(to: 2, over: .seconds(1), bounce: 0.4)
        #expect(keyed.moves.map(\.length) == held.moves.map(\.length))
        for step in 0...20 {
            let moment = Moment.milliseconds(step * 100)
            #expect(keyed.value(at: moment) == held.value(at: moment))
        }
    }

    /// At 120 beats a minute a beat is half a second; counted from 0, from when the first one is.
    @Test func aTempoNamesMomentsByTheirBeat() throws {
        let tempo = try #require(Tempo(beatsPerMinute: 120, first: .milliseconds(25)))
        #expect(tempo.moment(ofBeat: 0) == .milliseconds(25))
        #expect(tempo.moment(ofBeat: 4) == .milliseconds(2025))
        #expect(tempo.moment(ofBeat: 22.5) == .milliseconds(11275))
        #expect(tempo.length(beats: 3) == .milliseconds(1500))
        #expect(tempo.cue("drop", onBeat: 8) == Cue("drop", at: .milliseconds(4025)))
    }

    @Test func aTempoHasAPace() {
        #expect(Tempo(beatsPerMinute: 0) == nil)
        #expect(Tempo(beatsPerMinute: -90) == nil)
        #expect(Tempo(beatsPerMinute: .nan) == nil)
    }
}

/// Ground of a size has its elements where its points say, from its top left, wherever it is itself.
struct GroundTests {
    static func boxes(_ scene: Scene) -> [Picture.Rectangle] { TransitionTests.boxes(scene, at: .start) }

    @Test func whatIsOnGroundIsAtItsPoints() {
        let scene = Scene(size: Size(width: 400, height: 300), length: .seconds(1)) {
            Ground(size: Size(width: 200, height: 100)) {
                Rectangle().size(Size(width: 20, height: 10)).fill(.white).at(Point(x: 30, y: 40))
                Rectangle().size(Size(width: 20, height: 10)).fill(.white).at(Point(x: 190, y: 95))
            }
        }
        // The ground is in the middle of the scene: its top left is at 100, 100.
        #expect(Self.boxes(scene).map(\.center) == [Point(x: 130, y: 140), Point(x: 290, y: 195)])
    }

    @Test func whatIsBiggerThanTheGroundMovesNothing() {
        let scene = Scene(size: Size(width: 400, height: 300), length: .seconds(1)) {
            Ground(size: Size(width: 200, height: 100)) {
                Rectangle().size(Size(width: 20, height: 10)).fill(.white).at(Point(x: 30, y: 40))
                // Far bigger than the ground, and beside the other, which it would hide.
                Rectangle().size(Size(width: 600, height: 400)).fill(.white).at(Point(x: 500, y: 300))
            }
            .at(Point(x: 100, y: 50))
        }
        #expect(Self.boxes(scene).map(\.center) == [Point(x: 30, y: 40), Point(x: 500, y: 300)])
    }
}

/// A camera on a point so far from its middle shows that point of what it holds in the middle of the picture.
struct CameraOffsetTests {
    @Test func aCameraIsOnAPointFromItsMiddle() {
        func seen(at seconds: Double) -> [Point] {
            let scene = Scene(size: Size(width: 1000, height: 500), length: .seconds(2)) {
                Camera(
                    zoom: Scale(2), offset: Track(Point(x: 0, y: 0)).linear(to: Point(x: 100, y: -50), over: .seconds(2))
                ) {
                    Ground(size: Size(width: 1000, height: 500)) {
                        Rectangle().size(Size(width: 10, height: 10)).fill(.white).at(Point(x: 500, y: 250))
                        Rectangle().size(Size(width: 10, height: 10)).fill(.white).at(Point(x: 600, y: 200))
                    }
                }
            }
            return TransitionTests.boxes(scene, at: .seconds(seconds)).map(\.center)
        }
        // On its middle, the ground's middle is the picture's; what's 100 across and 50 up is twice as far off.
        #expect(seen(at: 0) == [Point(x: 500, y: 250), Point(x: 700, y: 150)])
        // On that point by the end, it's the one in the middle.
        #expect(seen(at: 2) == [Point(x: 300, y: 350), Point(x: 500, y: 250)])
    }
}
