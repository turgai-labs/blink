import Blink
import Testing

@_spi(Reading) @testable import BlinkLayout

/// What a composition says changes, ahead of drawing it, against the pictures it then makes.
struct ChangeTests {
    static var dot: Size { Size(width: 20, height: 20) }
    static func composition(@ElementBuilder _ elements: () -> Elements) -> Composition {
        Composition(
            Scene(size: Size(width: 400, height: 200), length: .seconds(3), elements),
            measure: CompositionTests.measure)
    }
    static func ms(_ count: Int64) -> Moment { .start + .milliseconds(count) }

    /// Every kind of thing that changes, each for only some of the time, with nothing changing in the last second.
    static var scenes: [Composition] {
        let wait = Track(Point(x: 50, y: 50)).hold(for: .milliseconds(500))
        return [
            composition {
                Rectangle().size(dot).fill(.white).at(wait.linear(to: Point(x: 300, y: 90), over: .seconds(1)))
                Rectangle().size(dot).fill(.white).at(Point(x: 200, y: 150))
            },
            composition {
                Rectangle().size(dot).fill(.white)
                    .at(wait.move(to: Point(x: 300, y: 50), through: Point(x: 150, y: 10), over: .seconds(1)))
            },
            composition {
                Rectangle().size(dot).fill(.white).at(wait.spring(to: Point(x: 300, y: 90), over: .seconds(1)))
            },
            composition {
                Rectangle().size(dot).fill(.white)
                    .rotation(Track(Angle.zero).hold(for: .seconds(1)).slowInOut(to: .degrees(90), over: .seconds(1)))
                    .at(Point(x: 80, y: 80))
            },
            composition {
                Rectangle().size(dot).fill(
                    Track(Color.white).hold(for: .seconds(1)).move(to: .black, over: .zero, .linear)
                )
                .at(Point(x: 80, y: 80))
            },
            composition {
                Group {
                    Rectangle().size(dot).fill(Track(Color.white).linear(to: .black, over: .seconds(1)))
                    Rectangle().size(dot).fill(.white).opacity(Track(Opacity.solid).linear(to: 0.5, over: .seconds(1)))
                }.at(Point(x: 120, y: 60))
            },
            composition {
                Rectangle().size(dot).fill(.white).rotation(Track(.zero).linear(to: .degrees(90), over: .seconds(1)))
                    .blur(radius: 3).at(Point(x: 80, y: 80))
            },
        ]
    }

    /// From any frame to the next, and over a few: a layer that's said to be still draws the same, and what one draws is
    /// within its area.
    @Test(arguments: 0..<7) func whatItSaysIsWhatItsPicturesShow(_ index: Int) {
        let composition = Self.scenes[index]
        var said = Set<Layer.Change>()
        for step in [1, 7] {
            let moments = stride(from: 0, to: composition.scene.frames.count, by: step).map {
                composition.scene.rate.moment(of: composition.scene.frames[$0])
            }
            for (before, after) in zip(moments, moments.dropFirst()) {
                for layer in composition.layers {
                    let change = layer.change(during: before...after)
                    said.insert(change)
                    let held = [Composition.Held(layer: layer)]
                    let drawn = [before, after].map { composition.picture(of: held, at: $0).items.all }
                    if change == .none { #expect(drawn[0] == drawn[1]) }
                    guard let area = layer.area(during: before...after),
                        let reach = Picture.reach(of: drawn[0] + drawn[1])
                    else { continue }
                    #expect(area.grown(by: 0.001).joined(reach) == area.grown(by: 0.001))
                }
            }
        }
        // It tells when nothing changes, and that something does.
        #expect(said.contains(.none) && said.count > 1)
    }

    @Test func aLayerIsStillMovedOrRedrawn() {
        let layers = Self.composition {
            Rectangle().size(Self.dot).fill(.white)
            Rectangle().size(Self.dot).fill(.white).rotation(Track(.zero).linear(to: .degrees(90), over: .seconds(1)))
            Rectangle().size(Self.dot).fill(Track(Color.white).linear(to: .black, over: .seconds(1)))
            Rectangle().size(Self.dot).fill(Track(Color.white).linear(to: .white, over: .seconds(1)))
        }.layers
        #expect(layers.map { $0.change(during: .start...Self.ms(3000)) } == [.none, .moved, .redrawn, .none])
        #expect(layers.map { $0.change(during: Self.ms(1000)...Self.ms(3000)) } == [.none, .none, .none, .none])
    }

    /// It leaves and comes back: the same at both ends, but not all through.
    @Test func whatComesBackHasMoved() {
        let layer = Self.composition {
            Rectangle().size(Self.dot).fill(.white)
                .at(
                    Track(Point.zero).linear(to: Point(x: 90, y: 0), over: .seconds(1)).linear(
                        to: .zero, over: .seconds(1)))
        }.layers[0]
        #expect(layer.change(during: Self.ms(0)...Self.ms(2000)) == .moved)
    }

    /// A function of time might do anything, so it always changes.
    @Test func whatIsntKnownChanges() {
        let layer = Self.composition {
            Rectangle().size(Self.dot).fill(.white).opacity(Animated.function { _ in Opacity.solid })
        }.layers[0]
        #expect(layer.change(during: Self.ms(0)...Self.ms(1)) == .moved)
    }
}

/// A scene cut where something changes.
struct PiecesTests {
    /// What a group only holds in place is cut out of it, and what's still is one piece.
    @Test func aGroupIsOpened() {
        let pieces = ChangeTests.composition {
            Group {
                Rectangle().size(ChangeTests.dot).fill(.white).at(Point(x: 20, y: 20))
                Rectangle().size(ChangeTests.dot).fill(.white)
                    .rotation(Track(.zero).linear(to: .degrees(90), over: .seconds(1))).at(Point(x: 100, y: 20))
                Rectangle().size(ChangeTests.dot).fill(.white).at(Point(x: 180, y: 20))
            }.at(Point(x: 200, y: 100))
        }.pieces { _ in true }
        #expect(pieces.map(\.isStill) == [true, false])
        #expect(pieces.map(\.layers.count) == [2, 1])
        #expect(pieces[1].area != nil && pieces[1].layers[0].layer.atRest(during: .start...ChangeTests.ms(3000)) != nil)
    }

    /// Drawn piece by piece, a scene shows all it does as one.
    @Test(arguments: 0..<7) func piecesDrawAllOfIt(_ index: Int) {
        let composition = ChangeTests.scenes[index]
        for milliseconds in [0, 700, 1300, 2500] {
            let moment = ChangeTests.ms(Int64(milliseconds))
            let inPieces = composition.pieces { _ in true }.flatMap {
                composition.picture(of: $0.layers, at: moment).items.all
            }
            #expect(Set(inPieces) == Set(composition.picture(at: moment).items.all))
        }
    }

    /// It's still until it moves, and once it has.
    @Test func aPieceChangesOnlyWhileItMoves() throws {
        let composition = ChangeTests.scenes[3]
        let stretches = composition.stretches(changing: composition.layers.map { Composition.Held(layer: $0) })
        let stretch = try #require(stretches.first)
        #expect(stretches.count == 1)
        #expect(stretch.lowerBound > ChangeTests.ms(800) && stretch.lowerBound <= ChangeTests.ms(1000))
        #expect(stretch.upperBound >= ChangeTests.ms(2000) && stretch.upperBound < ChangeTests.ms(2200))
    }
}
