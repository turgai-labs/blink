import Blink
import Testing

struct TrackTests {
    let track = Track<Double>(0).hold(for: 1).linear(to: 10, over: 2).spring(to: 20, over: 1)

    @Test func holdsThenMoves() {
        #expect(track.value(at: 0.5) == 0)
        #expect(track.value(at: 2) == 5)
        #expect(track.value(at: 3) == 10)
    }

    @Test func endsAtItsLastValue() {
        #expect(track.value(at: 4) == 20)
        #expect(track.value(at: 99) == 20)
    }

    @Test func holdsUntilACue() {
        let late = Track<Double>(1).hold(until: Cue("go", at: 5)).linear(to: 2, over: 1)
        #expect(late.value(at: 4.9) == 1)
        #expect(late.value(at: 5.5) == 1.5)
    }

    @Test func springsOvershootThenSettle() {
        let values = (0...100).map { track.value(at: Moment(seconds: 3 + Double($0) / 100) ?? .start) }
        #expect(values.contains { $0 > 20 })
        #expect(values.last == 20)
    }
}

struct SceneTests {
    func boxes(_ scene: Scene, at moment: Moment) -> [Picture.Box] {
        scene.picture(at: moment).items.compactMap {
            if case .box(let box) = $0 { box } else { nil }
        }
    }

    @Test func aRunShowsFromItsStartUntilItsCutOnItsOwnTime() {
        let scene = Scene(length: 4) {
            Run("later", from: 1, end: .after(2)) {
                Box("grows", size: Track(Size.zero).linear(to: Size(10, 10), over: 1))
            }
        }
        #expect(boxes(scene, at: 0.5).isEmpty)
        #expect(boxes(scene, at: 1.5).first?.size == Size(5, 5))
        #expect(boxes(scene, at: 3.5).isEmpty)
    }

    @Test func aGroupMovesAndScalesWhatItHolds() {
        let scene = Scene(length: 1) {
            Group("pair") {
                Box("box", size: Size(10, 20)).at(Point(5, 0)).radius(4)
            }
            .offset(Point(100, 100))
            .scale(2)
        }
        let box = boxes(scene, at: 0).first
        #expect(box?.center == Point(110, 100))
        #expect(box?.size == Size(20, 40))
        #expect(box?.radius == 8)
        #expect(box?.path.description == "pair/box")
    }

    @Test func aRadiusNeverPassesHalfTheShorterSide() {
        let scene = Scene(length: 1) { Box("pill", size: Size(100, 20)).radius(50) }
        #expect(boxes(scene, at: 0).first?.radius == 10)
    }
}

struct ColorTests {
    @Test func sRGBRoundTripsThroughDisplayP3() {
        let blue = Color(sRGB: 0x2864e8)
        let back = blue.sRGB
        #expect(abs(back.red - 0x28 / 255.0) < 0.0005)
        #expect(abs(back.green - 0x64 / 255.0) < 0.0005)
        #expect(abs(back.blue - 0xe8 / 255.0) < 0.0005)
    }

    @Test func vividP3ColoursFallOutsideSRGB() {
        #expect(Color(displayP3: 1, 0, 0).sRGB.red > 1)
    }
}
