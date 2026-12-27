import Blink
import Testing

@_spi(Reading) @testable import BlinkLayout

/// What a composition says of each thing's life, ahead of drawing it, against the pictures it then makes.
struct LivesTests {
    private static let dot = Size(width: 20, height: 20)
    private static func at(_ seconds: Double) -> Moment { .start + .seconds(seconds) }

    private static func composition(@ElementBuilder _ elements: () -> Elements) -> Composition {
        Composition(
            Scene(size: Size(width: 400, height: 200), length: .seconds(7), elements),
            measure: CompositionTests.measure)
    }

    /// A card in a run from one second to six: it fades in from two to two and a half, slides from three to four,
    /// and fades out from four and a half to five.
    private static var card: Composition {
        composition {
            Run(from: .start + .seconds(1), end: .after(.seconds(5))) {
                Rectangle().size(dot).fill(.white)
                    .at(
                        Track(Point(x: 50, y: 50)).hold(for: .seconds(2))
                            .linear(to: Point(x: 300, y: 50), over: .seconds(1))
                    )
                    .opacity(
                        Track(Opacity.unseen).hold(for: .seconds(1)).linear(to: .solid, over: .milliseconds(500))
                            .hold(for: .seconds(2)).linear(to: .unseen, over: .milliseconds(500)))
            }
        }
    }

    @Test func aLifeIsWhileItCanBeSeenAndItsChangesAreInsideIt() throws {
        let composition = Self.card
        // The card itself, inside its run.
        var card = composition.layers[0]
        composition.visitLayers { card = $0 }
        let lives = try #require(composition.lives()[card.identity])
        try #require(lives.count == 1)
        // Not from when its run starts, nor to when it's cut: there's nothing then.
        #expect(lives[0].from == Self.at(2) && lives[0].until == Self.at(5))
        // The run that holds it lives as long, and what happens in it is that what it holds changes.
        let run = try #require(composition.lives()[composition.layers[0].identity])
        #expect(run.map(\.from) == [Self.at(2)] && run.map(\.until) == [Self.at(5)])
        #expect(run[0].changes.map(\.kind) == [.redrawn, .redrawn, .redrawn])
        #expect(
            lives[0].changes == [
                Layer.Changed(from: Self.at(2), until: Self.at(2.5), kind: .moved),
                Layer.Changed(from: Self.at(3), until: Self.at(4), kind: .moved),
                Layer.Changed(from: Self.at(4.5), until: Self.at(5), kind: .moved),
            ])
    }

    @Test func whatComesTwiceHasTwoLives() throws {
        // There for a second, gone for two, there for one more.
        let composition = Self.composition {
            Rectangle().size(Self.dot).fill(.white)
                .opacity(
                    Track(Opacity.solid).hold(for: .seconds(1)).move(to: .unseen, over: .zero, .linear)
                        .hold(for: .seconds(2)).move(to: .solid, over: .zero, .linear).hold(for: .seconds(1))
                        .move(to: .unseen, over: .zero, .linear))
        }
        let lives = try #require(composition.lives()[composition.layers[0].identity])
        #expect(lives.map(\.from) == [Self.at(0), Self.at(3)] && lives.map(\.until) == [Self.at(1), Self.at(4)])
    }

    @Test func whatsNeverThereHasNoLife() throws {
        let clear = Color(displayP3: 1, 1, 1, alpha: .unseen)
        let composition = Self.composition {
            Rectangle().size(Self.dot).fill(clear)
            Rectangle().size(Self.dot).fill(.white).opacity(0)
            Rectangle().size(Self.dot).fill(.white).scale(Scale(clamping: 0))
        }
        for layer in composition.layers { #expect(composition.lives()[layer.identity] == []) }
    }

    /// A dot, and a solid wall that's all over it from one second to two.
    private static var hidden: Composition {
        composition {
            Rectangle().size(dot).fill(.white).at(Point(x: 100, y: 100))
            Run(from: .start + .seconds(1), end: .after(.seconds(1))) {
                Rectangle().size(Size(width: 200, height: 150)).fill(.black).at(Point(x: 100, y: 100))
            }
        }
    }

    @Test func whatsAllBehindSomethingSolidIsNothingForAsLong() throws {
        let composition = Self.hidden
        let lives = try #require(composition.seen[composition.layers[0].identity])
        #expect(lives.map(\.from) == [Self.at(0), Self.at(2)] && lives.map(\.until) == [Self.at(1), nil])
    }

    /// A wall that slides across a dot hides it while it's all over it, and only then.
    @Test func whatSlidesOverAThingHidesItAsItPasses() throws {
        let composition = Self.composition {
            Rectangle().size(Self.dot).fill(.white).at(Point(x: 100, y: 100))
            Rectangle().size(Size(width: 200, height: 150)).fill(.black)
                .at(Track(Point(x: -200, y: 100)).linear(to: Point(x: 600, y: 100), over: .seconds(2)))
        }
        let lives = try #require(composition.seen[composition.layers[0].identity])
        try #require(lives.count == 2)
        // Gone a little after half a second and back a little before one, as the wall's edges pass it.
        let (gone, back) = (try #require(lives[0].until), lives[1].from)
        #expect(Self.at(0.5) < gone && gone < Self.at(0.6) && Self.at(0.9) < back && back < Self.at(1))
        for frame in composition.scene.frames {
            let moment = composition.scene.rate.moment(of: frame)
            let isIn = composition.picture(at: moment).items.all.contains {
                $0.identity == composition.layers[0].identity
            }
            #expect(
                !isIn || lives.contains { $0.holds(moment) },
                "the dot is in the picture at \(moment), outside its lives")
        }
    }

    /// A wall that slides over a dot, shifts while it's over it, rests, and slides away hides the dot once, from when
    /// it's all over it until it no longer is: not again at each moment the wall starts or stops.
    @Test func whatStaysBehindSomethingThatShiftsIsNothingAllThrough() throws {
        let composition = Self.composition {
            Rectangle().size(Self.dot).fill(.white).at(Point(x: 100, y: 100))
            Rectangle().size(Size(width: 200, height: 150)).fill(.black)
                .at(
                    Track(Point(x: -200, y: 100)).linear(to: Point(x: 100, y: 100), over: .seconds(1))
                        .hold(for: .seconds(1)).linear(to: Point(x: 120, y: 100), over: .seconds(1))
                        .hold(for: .seconds(1)).linear(to: Point(x: 600, y: 100), over: .seconds(1)))
        }
        let lives = try #require(composition.seen[composition.layers[0].identity])
        print("DEBUGLIVES", lives.map { "\($0.from.sinceStart)…\($0.until.map { "\($0.sinceStart)" } ?? "end")" })
        try #require(lives.count == 2)
        let (gone, back) = (try #require(lives[0].until), lives[1].from)
        #expect(gone < Self.at(1) && Self.at(4) < back)
    }

    /// A dot that slides about, all the time behind a wall that stays: it lives all through, and is never seen. Things
    /// that move together behind it go as the one thing that holds them.
    @Test func whatMovesBehindSomethingThatStaysIsNeverSeen() throws {
        let composition = Self.composition {
            Rectangle().size(Self.dot).fill(.white)
                .at(Track(Point(x: 60, y: 100)).linear(to: Point(x: 140, y: 110), over: .seconds(7)))
            Stack(.layered) {
                Rectangle().size(Self.dot).fill(.white)
                Circle().size(Self.dot).fill(.white)
            }
            .at(Track(Point(x: 140, y: 60)).linear(to: Point(x: 60, y: 70), over: .seconds(7)))
            Rectangle().size(Size(width: 200, height: 150)).fill(.black).at(Point(x: 100, y: 100))
        }
        let (dot, pair) = (composition.layers[0], composition.layers[1])
        #expect(composition.lives()[dot.identity]?.count == 1 && composition.seen[dot.identity] == [])
        #expect(composition.seen[pair.identity] == [])
        #expect(composition.covered.things[pair.identity] == [composition.whole])
        #expect(composition.picture(at: Self.at(3)).everyItem.count == 1)
    }

    /// A box whose shadow falls beside it, under a panel that covers the box and not the shadow: the box stays, as
    /// its shadow is made from it.
    @Test func whatsBehindSomethingStaysWhileWhatsMadeFromItShows() {
        let composition = Self.composition {
            Stack(.layered) {
                Rectangle().size(Self.dot).fill(.white)
            }
            .shadow(color: .white, radius: 2, x: 45, y: 0).at(Point(x: 200, y: 100))
            Rectangle().size(Size(width: 32, height: 32)).fill(.black).at(Point(x: 200, y: 100))
        }
        // The shadowed stack, the box in it, and the panel.
        #expect(composition.picture(at: Self.at(1)).everyItem.count == 3)
        #expect(composition.covered.things.isEmpty)
    }

    /// A panel that's over something for all of the scene but its last moment, when its run has ended: what was behind
    /// it is in the picture of that moment.
    @Test func whatStopsCoveringAsTheSceneEndsShowsWhatsBehindIt() {
        let composition = Composition(
            Scene(size: Size(width: 400, height: 200), length: .seconds(3)) {
                Rectangle().size(Self.dot).fill(.white).at(Point(x: 100, y: 100))
                Run(from: .start, end: .after(.seconds(3))) {
                    Rectangle().size(Size(width: 200, height: 150)).fill(.black).at(Point(x: 100, y: 100))
                }
            }, measure: CompositionTests.measure)
        #expect(composition.picture(at: Self.at(2.9)).everyItem.count == 1)
        let last = composition.picture(at: Self.at(3)).everyItem
        #expect(last.count == 1 && last.first?.identity == composition.layers[0].identity)
        // And one that's still there as the scene ends covers to the end.
        let stays = Self.composition {
            Rectangle().size(Self.dot).fill(.white).at(Point(x: 100, y: 100))
            Rectangle().size(Size(width: 200, height: 150)).fill(.black).at(Point(x: 100, y: 100))
        }
        #expect(stays.picture(at: Self.at(7)).everyItem.map(\.identity) == [stays.layers[1].identity])
    }

    /// Working out what's behind what goes by what the scene says happens, not by how long it is: a scene a thousand
    /// times as long, with the same things doing the same, takes about as long.
    @Test func howLongASceneIsDoesntMakeItLongerToWorkOut() {
        func time(_ length: Length) -> Duration {
            ContinuousClock().measure {
                for _ in 0..<5 {
                    let composition = Composition(
                        Scene(size: Size(width: 400, height: 200), length: length) {
                            for index in 0..<50 {
                                Rectangle().size(Self.dot).fill(.white)
                                    .at(Point(x: Double(20 + index * 7), y: 100))
                            }
                            Rectangle().size(Size(width: 60, height: 60)).fill(.black)
                                .at(Track(Point(x: 0, y: 100)).linear(to: Point(x: 400, y: 100), over: length))
                        }, measure: CompositionTests.measure)
                    _ = composition.seen
                }
            }
        }
        #expect(time(.seconds(1000)) < time(.seconds(1)) * 4 + .milliseconds(50))
    }

    /// A run is a time of its own and not a space: with a run around them that starts with the scene, things are
    /// where they are with none. Placed by a point, sized by a stack, one of a line, a wide thing beside a small one,
    /// under a mask, and a run in a run.
    @Test func aRunLeavesThingsWhereTheyAre() {
        @ElementBuilder func things() -> Elements {
            Rectangle().size(Self.dot).fill(.white).at(Point(x: 300, y: 40))
            Rectangle().size(Size(width: 900, height: 30)).fill(.white).at(Point(x: 120, y: 150))
            Circle().size(Self.dot).fill(.white)
            Stack(.layered) {
                Rectangle().size(Size(width: 60, height: 40)).fill(.white)
                Circle().size(Self.dot).fill(.black).at(Point(x: 10, y: 10))
            }
            .at(Point(x: 80, y: 60))
            Rectangle().size(Size(width: 50, height: 50)).fill(.white).at(Point(x: 350, y: 150))
                .mask { Circle().size(Size(width: 30, height: 30)) }
        }
        func rectangles(_ composition: Composition) -> [Rect] {
            composition.picture(at: Self.at(1)).everyItem.compactMap(\.reach)
        }
        let plain = rectangles(Self.composition { things() })
        #expect(rectangles(Self.composition { Run(from: .start) { things() } }) == plain)
        #expect(rectangles(Self.composition { Run(from: .start) { Run(from: .start) { things() } } }) == plain)
        // One of a line of things: each of its own takes its place in the line.
        func line(@ElementBuilder _ middle: () -> Elements) -> [Rect] {
            rectangles(
                Self.composition {
                    Stack(.horizontal, spacing: 10) {
                        Rectangle().size(Self.dot).fill(.white)
                        middle()
                        Circle().size(Self.dot).fill(.white)
                    }
                })
        }
        @ElementBuilder func pair() -> Elements {
            Rectangle().size(Size(width: 40, height: 30)).fill(.white)
            Rectangle().size(Size(width: 30, height: 50)).fill(.white)
        }
        #expect(line { Run(from: .start) { pair() } } == line { pair() })
        // One under another, the same.
        func column(@ElementBuilder _ middle: () -> Elements) -> [Rect] {
            rectangles(
                Self.composition {
                    Stack(.vertical, spacing: 6) {
                        Circle().size(Self.dot).fill(.white)
                        middle()
                        Rectangle().size(Self.dot).fill(.white)
                    }
                })
        }
        #expect(column { Run(from: .start) { pair() } } == column { pair() })
        #expect(column { Run(from: .start) { Run(from: .start) { pair() } } } == column { pair() })
    }

    /// What a run is given goes to each thing it holds, as what a group is given does: where it is, how big, how
    /// turned and how opaque, the room around it, a frame, and a mask.
    @Test func whatARunIsGivenGoesToEachThingItHolds() {
        @ElementBuilder func things() -> Elements {
            Rectangle().size(Size(width: 40, height: 30)).fill(.white).at(Point(x: 300, y: 40))
            Circle().size(Self.dot).fill(.white)
            Rectangle().size(Size(width: 900, height: 30)).fill(.white)
        }
        func drawn(_ composition: Composition) -> [Picture.Item] { composition.picture(at: Self.at(1)).everyItem }
        func same(_ one: Composition, _ other: Composition) -> Bool {
            // The things are the same; what each is known by has the run in it or doesn't.
            let (ones, others) = (drawn(one), drawn(other))
            return ones.count == others.count
                && zip(ones, others).allSatisfy { $0.reach == $1.reach && $0.placement == $1.placement }
        }
        #expect(
            same(
                Self.composition { Run(from: .start) { things() }.scale(1.5).rotation(.degrees(20)).opacity(0.5) },
                Self.composition { Group { things() }.scale(1.5).rotation(.degrees(20)).opacity(0.5) }))
        #expect(
            same(
                Self.composition { Run(from: .start) { things() }.at(Point(x: 120, y: 90)) },
                Self.composition { Group { things() }.at(Point(x: 120, y: 90)) }))
        #expect(
            same(
                Self.composition { Run(from: .start) { things() }.padding(12).frame(width: 200) },
                Self.composition { Group { things() }.padding(12).frame(width: 200) }))
        #expect(
            same(
                Self.composition { Run(from: .start) { things() }.mask { Circle().size(Self.dot) } },
                Self.composition { Group { things() }.mask { Circle().size(Self.dot) } }))
    }

    /// A thing is in a picture only inside a life of its own, and all through one but at the moment it comes.
    @Test(arguments: 0...ChangeTests.scenes.count + 1) func aThingIsInAPictureExactlyInsideItsLives(_ index: Int) {
        let composition = ([Self.card, Self.hidden] + ChangeTests.scenes)[index]
        let lives = composition.seen
        for frame in composition.scene.frames {
            let moment = composition.scene.rate.moment(of: frame)
            // Everything in the scene's picture then, and all each of those is a part of.
            var seen: Set<Identity> = []
            composition.picture(at: moment).visit { item in
                var holder = Identity.scene
                for step in item.identity.steps {
                    holder = holder.appending(step)
                    seen.insert(holder)
                }
            }
            for layer in composition.layers {
                var isIn = false
                layer.visit { isIn = isIn || seen.contains($0.identity) }
                let life = (lives[layer.identity] ?? []).first { $0.holds(moment) }
                #expect(!isIn || life != nil, "\(layer.identity) is in the picture at \(moment), outside its lives")
                if let life, life.from != moment {
                    #expect(isIn, "\(layer.identity) isn't in the picture at \(moment), inside a life")
                }
            }
        }
    }
}
