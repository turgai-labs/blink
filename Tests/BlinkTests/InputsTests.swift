import Blink
import Testing

@testable import BlinkLayout
@testable import BlinkWeb

/// What's given is what everything's worked out by: where things are, on whose time, and what an output samples.
struct InputsTests {
    static func ms(_ count: Int64) -> Moment { .start + .milliseconds(count) }
    static var speed: InputKey<Double> { InputKey("speed", fallback: 1) }
    static var dot: some Element { Circle().size(Size(width: 20, height: 20)).fill(.white) }
    static var across: Track<Point> {
        Track(Point(x: 100, y: 100)).linear(to: Point(x: 500, y: 100), over: .seconds(4))
    }
    /// Its own time as fast as the input says.
    static var paced: Animated<Moment> {
        .function { moment, inputs in Moment(sinceStart: moment.sinceStart.scaled(by: inputs[speed])) }
    }

    /// One that follows what an input chooses is sampled where that one changes, however shortly.
    @Test(arguments: [false, true]) func aChosenOnesShortMoveIsWritten(isFunction: Bool) {
        let which = InputKey<Placement>("which", fallback: .place(of: "still"))
        let follows: Animated<Placement> = isFunction ? .function { $1[which] } : .input(which)
        let hop = Track(Point(x: 300, y: 50)).move(to: Point(x: 777, y: 50), over: .milliseconds(1010), .hold)
            .move(to: Point(x: 300, y: 50), over: .milliseconds(10), .hold)
        let scene = SpaceTests.composition {
            Self.dot.named("still").at(Point(x: 100, y: 50))
            Self.dot.named("hops").at(hop)
            Self.dot.at(follows.mapLinearly { $0 + .offset(y: 100) })
        }
        let given = Inputs.none.with(which, .place(of: "hops"))
        #expect(SpaceTests.centers(scene, at: Self.ms(1015), given).last == Point(x: 777, y: 150))
        #expect(SVGRenderer.drawing(of: scene, inputs: given).contains("767,140"))
        #expect(!SVGRenderer.drawing(of: scene).contains("767,140"))
    }

    /// A time that's an input's is the same for a layer, for what follows it, and on the web.
    @Test func aTimeThatsAnInputsIsReadByAll() {
        let scene = SpaceTests.composition {
            Self.dot.at(Self.across).named("lead").currentTime(Self.paced)
            Self.dot.at(.place(of: "lead"))
        }
        let given = Inputs.none.with(Self.speed, 2)
        let centers = SpaceTests.centers(scene, at: Self.ms(1000), given)
        #expect(centers.count == 2 && centers.first == centers.last)
        let own = scene.layers.last?.position.value(own: Self.ms(1000), scene: Self.ms(1000), given)
        #expect(own == centers.last)
        // Twice as fast it's at the end halfway, so nothing's still on its way after.
        let still = SVGRenderer.drawing(of: scene, at: Self.ms(1000), inputs: given)
        let slow = SVGRenderer.drawing(of: scene, at: Self.ms(2000))
        #expect(still == slow)
    }

    /// What an event's moment is on such a time is where it's sampled.
    @Test func anEventOnAnInputsTimeIsWritten() {
        let blink = Animated<Double>.function(jumps: [Self.ms(1010), Self.ms(1020)]) { moment, _ in
            !(moment < Self.ms(1010)) && moment < Self.ms(1020) ? 1 : 0
        }
        let window = Run.Window(start: .start, end: .withHolder, pace: .course(Self.paced))
        let keying = Keying(length: .seconds(4), sampling: 30, inputs: Inputs.none.with(Self.speed, 2))
        #expect(ChangesTests.steps(keying.keys(blink, timing: Timing.scene.inside(window))) == [505, 510])
    }

    /// A background filling a frame, and as much of a line as shows, are as big as the input says.
    @Test func sizesAreAsGiven() {
        let share = InputKey<Double>("share", fallback: 0)
        let given = Inputs.none.with(share, 0.5)
        let frame = Animated<Size>.function { Size(width: Distance(clamping: 100 * $1[share]), height: 40) }
        let extent = Animated<Extent>.function { Extent(share: 1 + $1[share], fixed: .zero) }
        #expect(
            Composition.filling(extent, frame).value(at: .start, given) == Size(width: 75, height: 60))
        let line = SpaceTests.composition {
            Line(from: .point(x: 0, y: 0), to: .point(x: 100, y: 0)).stroke(.white, width: 2)
                .trim(from: .function { $1[share] / 2 }, to: .function { $1[share] })
        }
        let page = SVGRenderer.drawing(of: line, inputs: given)
        #expect(page.contains("stroke-dasharray=\"0.25 1\""))
    }

    /// How loud a sound is goes by its time as it's given.
    @Test func aVolumeIsOnTheTimeGiven() {
        let fades = Animated<Volume>.track(Track(.silent).linear(to: .full, over: .seconds(4)))
        let window = Run.Window(start: .start, end: .withHolder, pace: .course(Self.paced))
        let loudness = Loudness.full.given([fades], muted: false, on: Timing.scene.inside(window))
        #expect(loudness.volume(Self.ms(1000), Inputs.none.with(Self.speed, 2)).value == 0.5)
    }
}
