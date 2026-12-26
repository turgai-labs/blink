import Blink
import Testing

@_spi(Reading) @testable import BlinkLayout

/// What changes is known from a scene's tracks, before anything's drawn. So what to do about it can be decided in one
/// place and done in another: only what a layer shows crosses, and only for the layers that aren't as they were.
struct DecidedElsewhereTests {
    /// What there is to say of one piece of a scene since the last moment.
    enum News: Sendable {
        /// It looks as it did: what was drawn of it stays.
        case same
        /// It isn't as it was: what it shows now, and whether it only moved.
        case shows(Picture.Items, onlyMoved: Bool)
    }

    /// Decides, from a scene's own changes: it works out only the pieces that changed. A piece is what Blink already
    /// cuts a scene into to draw it in parts, down through the groups that only hold things.
    struct Deciding {
        let composition: Composition
        private let pieces: [Composition.Piece]
        private var last: Moment?

        init(_ composition: Composition) {
            self.composition = composition
            pieces = composition.pieces { _ in true }
        }

        var count: Int { pieces.count }

        mutating func news(at moment: Moment) -> [News] {
            defer { last = moment }
            return pieces.map { piece in
                var (changes, onlyMoved) = (last == nil, last != nil)
                if let last {
                    let stretch = min(last, moment)...max(last, moment)
                    for held in piece.layers {
                        switch held.layer.change(during: stretch) {
                        case .none: break
                        case .moved: changes = true
                        case .redrawn: (changes, onlyMoved) = (true, false)
                        }
                    }
                }
                guard changes else { return .same }
                return .shows(composition.picture(of: piece.layers, at: moment).items, onlyMoved: onlyMoved)
            }
        }
    }

    /// Does: it keeps what each piece shows, and has the picture that makes.
    struct Doing {
        let size: Size
        let background: Color
        private var shown: [Picture.Items] = []

        init(_ scene: Scene) { (size, background) = (scene.size, scene.background) }

        mutating func perform(_ news: [News]) {
            if shown.isEmpty { shown = news.map { _ in Picture.Items([]) } }
            for (place, one) in news.enumerated() {
                if case .shows(let items, _) = one { shown[place] = items }
            }
        }

        var picture: Picture {
            Picture(
                size: size, background: background,
                items: Picture.uncovered(shown.flatMap(\.all), in: Rect(origin: .zero, size: size)))
        }
    }

    /// Things that come and go, move, are masked, blurred and seen through glass.
    static func busy() -> Composition {
        SeenTests.composition {
            Rectangle().size(Size(width: 200, height: 100)).fill(Color(sRGB: 0x203040))
            Rectangle().size(Size(width: 20, height: 20)).fill(.white)
                .at(Track(Point(x: 20, y: 50)).linear(to: Point(x: 180, y: 50), over: .seconds(2)))
            Run(from: .milliseconds(500), end: .after(.milliseconds(700))) {
                Rectangle().size(Size(width: 30, height: 30)).fill(.white).at(Point(x: 150, y: 30)).blur(radius: 3)
            }
            Stack(.layered) {
                Rectangle().size(Size(width: 60, height: 60)).fill(.white).opacity(SeenTests.later)
            }
            .mask { Rectangle().size(Size(width: 40, height: 40)) }
            Rectangle().size(Size(width: 50, height: 30)).glass()
                .at(Track(Point(x: 60, y: 70)).linear(to: Point(x: 140, y: 70), over: .seconds(1)))
        }
    }
    /// Moments through a scene two seconds long, forwards and then jumping about.
    static var moments: [Moment] {
        (0...40).map { Moment.start + .milliseconds($0 * 50) } + [
            .milliseconds(300), .seconds(2), .start, .milliseconds(1250),
        ]
    }

    /// In the same place: what's done from the news is the scene's own picture, at every moment.
    @Test func whatsDoneFromTheNewsIsThePicture() {
        var (deciding, doing) = (Deciding(Self.busy()), Doing(Self.busy().scene))
        let check = Self.busy()
        var (same, moved) = (0, 0)
        for moment in Self.moments {
            let news = deciding.news(at: moment)
            for one in news {
                switch one {
                case .same: same += 1
                case .shows(_, let onlyMoved): if onlyMoved { moved += 1 }
                }
            }
            doing.perform(news)
            #expect(doing.picture == check.picture(at: moment))
        }
        // Most of the time most layers say nothing, and some only move.
        #expect(same > 0 && moved > 0)
    }

    actor Decider {
        private var deciding = Deciding(DecidedElsewhereTests.busy())
        func news(at moment: Moment) -> [News] { deciding.news(at: moment) }
    }

    /// On another actor: the news crosses, and nothing else does.
    @Test @MainActor func whatsDecidedOnOneActorIsDoneOnAnother() async {
        let decider = Decider()
        var doing = Doing(Self.busy().scene)
        let check = Self.busy()
        for moment in Self.moments {
            doing.perform(await decider.news(at: moment))
            #expect(doing.picture == check.picture(at: moment))
        }
    }

    /// Ahead: all the news first, with the scene; then done, without it.
    @Test func whatsDecidedAheadIsDoneLater() {
        let (ahead, scene): ([[News]], Scene) = {
            var deciding = Deciding(Self.busy())
            return (Self.moments.map { deciding.news(at: $0) }, deciding.composition.scene)
        }()
        var doing = Doing(scene)
        let check = Self.busy()
        for (news, moment) in zip(ahead, Self.moments) {
            doing.perform(news)
            #expect(doing.picture == check.picture(at: moment))
        }
    }
}
