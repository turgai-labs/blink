import Blink
import Testing

@_spi(Reading) @testable import BlinkLayout

/// Pictures made one from the last are the pictures the composition makes of each moment by itself.
struct PicturesTests {
    /// Forward frame by frame, then back, then here and there: whatever the last moment was.
    @Test(arguments: 0..<ChangeTests.scenes.count) func eachIsThePictureOfItsMoment(_ index: Int) {
        let composition = ChangeTests.scenes[index]
        let moments = composition.scene.frames.map { composition.scene.rate.moment(of: $0) }
        var pictures = composition.pictures()
        var differing = 0
        for moment in moments + moments.reversed()
            + stride(from: 0, to: moments.count, by: 7).map({ moments[($0 * 13) % moments.count] })
        {
            if pictures.picture(at: moment) != composition.picture(at: moment) { differing += 1 }
        }
        #expect(differing == 0)
    }

    /// A box that slides for a second and turns black at the moment it stops: the picture made from the last one is
    /// black there, as the picture of that moment is.
    @Test func whatJumpsAsSomethingElseEndsIsMadeAgain() {
        let composition = SeenTests.composition {
            Rectangle().size(Size(width: 10, height: 10))
                .fill(Track(Color.white).hold(for: .seconds(1)).move(to: .black, over: .zero, .linear))
                .at(Track(Point(x: 20, y: 50)).linear(to: Point(x: 150, y: 50), over: .seconds(1)))
        }
        var pictures = composition.pictures()
        for milliseconds in [0, 500, 1000, 1500] as [Int64] {
            let moment = Moment.start + .milliseconds(milliseconds)
            #expect(pictures.picture(at: moment) == composition.picture(at: moment), "at \(milliseconds) ms")
        }
    }
}
