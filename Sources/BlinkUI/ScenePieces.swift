#if canImport(SwiftUI)
    internal import Blink
    internal import BlinkLayout
    internal import SwiftUI

    /// A playing scene as views, one for each of its pieces: SwiftUI leaves alone what never changes, and each piece that
    /// does is asked for again only while it changes.
    struct ScenePieces: View {
        let composition: Composition
        let pieces: [SceneCut.Piece]
        let clock: SceneClock
        let inputs: Inputs
        let frames: DecodedFrames
        let glass: GlassMaps

        var body: some View {
            GeometryReader { room in
                let fit = Fit(composition.scene.size, in: room.size)
                ZStack(alignment: .topLeading) {
                    BlinkLayout.Picture.swiftUI(composition.scene.background)
                        .frame(width: fit.frame.width, height: fit.frame.height)
                        .offset(x: fit.origin.x, y: fit.origin.y)
                    ForEach(pieces.indices, id: \.self) { index in
                        Changing(turns: pieces[index].turns, clock: clock) { moment in
                            view(of: pieces[index], at: moment, fit: fit, room: room.size)
                        }
                    }
                }
                .frame(width: room.size.width, height: room.size.height, alignment: .topLeading)
                .clipped()
            }
        }

        @ViewBuilder private func view(of piece: SceneCut.Piece, at moment: Moment, fit: Fit, room: CGSize) -> some View
        {
            switch piece.drawing {
            case .again(let layers, let area):
                let frame = area.map { fit.pixels(of: $0, in: room) } ?? CGRect(origin: .zero, size: room)
                Canvas { context, _ in
                    context.translateBy(x: fit.origin.x - frame.minX, y: fit.origin.y - frame.minY)
                    context.scaleBy(x: fit.scale, y: fit.scale)
                    composition.picture(of: layers, at: moment, inputs).drawItems(
                        in: context, frames: frames.frame(for:), glass: glass)
                }
                .frame(width: frame.width, height: frame.height)
                .offset(x: frame.minX, y: frame.minY)
            case .moved(let layer, let rest, let corner, let reach):
                let place = layer.place(at: moment, inputs)
                let side = (reach * fit.scale).rounded(.up) * 2 + 2
                AtRest(composition: composition, rest: rest, side: side, scale: fit.scale)
                    .equatable()
                    .rotationEffect(.radians(place.rotation.radians))
                    .opacity(place.opacity.value)
                    .offset(
                        x: fit.origin.x + (corner.x + place.position.x) * fit.scale - side / 2,
                        y: fit.origin.y + (corner.y + place.position.y) * fit.scale - side / 2)
            }
        }
    }

    /// A layer that only moves, drawn once around its anchor.
    private struct AtRest: View, @MainActor Equatable {
        let composition: Composition
        let rest: Composition.Held
        let side: Double
        let scale: Double

        static func == (a: AtRest, b: AtRest) -> Bool {
            a.composition.token === b.composition.token && a.rest.layer.identity == b.rest.layer.identity
                && a.side == b.side && a.scale == b.scale
        }

        var body: some View {
            Canvas { context, _ in
                context.translateBy(x: side / 2, y: side / 2)
                context.scaleBy(x: scale, y: scale)
                composition.picture(of: [rest], at: .start).drawItems(
                    in: context, frames: { _ in nil }, glass: GlassMaps())
            }
            .frame(width: side, height: side)
        }
    }

    /// A view made again as often as the screen shows a frame while something changes, and only as it starts and stops
    /// otherwise.
    private struct Changing<Content: View>: View {
        let turns: [SceneCut.Turn]
        let clock: SceneClock
        @ViewBuilder let content: (Moment) -> Content

        var body: some View {
            // A timeline keeps the schedule it was made with, so there's none until it's known when it began.
            if clock.isRunning, turns.contains(where: \.isChanging) {
                TimelineView(clock.schedule(turns)) { turned in
                    let turn = clock.turn(at: turned.date, of: turns)
                    TimelineView(.animation(paused: !turn.isChanging)) { time in
                        // While it's still, as it is from when it stopped, however late that's noticed.
                        content(turn.isChanging ? clock.moment(at: time.date) : clock.held(turn.from))
                    }
                }
            } else {
                content(.start)
            }
        }
    }

    /// Where a scene is in a room it's fitted in, and how big.
    struct Fit {
        let origin: CGPoint
        let scale: Double
        let frame: CGSize

        init(_ size: Blink.Size, in room: CGSize) {
            let (width, height) = (size.width.points, size.height.points)
            scale = min(room.width / max(width, 1), room.height / max(height, 1))
            frame = CGSize(width: width * scale, height: height * scale)
            origin = CGPoint(x: (room.width - frame.width) / 2, y: (room.height - frame.height) / 2)
        }

        /// A rectangle of the scene in the room, on whole points and one more on every side, no further than the room.
        func pixels(of area: Rect, in room: CGSize) -> CGRect {
            let placed = CGRect(
                x: origin.x + area.origin.x * scale, y: origin.y + area.origin.y * scale,
                width: area.size.width.points * scale, height: area.size.height.points * scale)
            let shown = placed.insetBy(dx: -1, dy: -1).integral.intersection(CGRect(origin: .zero, size: room))
            return shown.isNull ? .zero : shown
        }
    }

    /// Which moment of a scene it is, by the clock on the wall.
    struct SceneClock {
        private enum Way {
            case loop
            /// Once, from when it began; at its start until it has.
            case once(began: Date?)
        }
        private let way: Way
        private let length: Double
        /// The scene's last frame, where it stays once it has played.
        private let last: Moment

        init(_ playing: Playing, _ scene: Blink.Scene, began: Date?) {
            way =
                switch playing {
                case .loop: .loop
                case .once: .once(began: began)
                }
            length = max(scene.length.seconds, 1 / Double(scene.rate.perSecond))
            last = scene.rate.moment(of: scene.frames[scene.frames.count - 1])
        }

        /// Whether it plays: once, it waits until it has begun.
        var isRunning: Bool { if case .once(nil) = way { false } else { true } }

        /// How long it has played this time round.
        private func played(at date: Date) -> Double {
            switch way {
            case .loop: date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: length)
            case .once(let began): max(0, date.timeIntervalSince(began ?? date))
            }
        }
        func moment(at date: Date) -> Moment { held(.seconds(played(at: date))) }

        /// A moment no later than it gets to.
        func held(_ moment: Moment) -> Moment {
            if case .once = way { min(moment, last) } else { moment }
        }

        /// The stretch it's in, which one that's a hair away has begun.
        func turn(at date: Date, of turns: [SceneCut.Turn]) -> SceneCut.Turn {
            let now = Moment.seconds(played(at: date) + 0.000_1)
            // Played round to its start again, it's in the first.
            if case .loop = way, played(at: date) + 0.000_1 >= length { return turns[0] }
            return turns.last { !(now < $0.from) } ?? turns[0]
        }

        func schedule(_ turns: [SceneCut.Turn]) -> Schedule { Schedule(clock: self, starts: turns.map(\.from.seconds)) }

        /// Every time a stretch begins.
        struct Schedule: TimelineSchedule {
            let clock: SceneClock
            let starts: [Double]

            func entries(from start: Date, mode: TimelineScheduleMode) -> AnySequence<Date> {
                switch clock.way {
                case .once(nil): return AnySequence([start])
                case .once(let began?):
                    // SwiftUI never comes to the last date of a schedule that ends, so one nothing starts at is after them.
                    let later = starts.map { began.addingTimeInterval($0) }.filter { start < $0 }
                    return AnySequence([start] + later + [.distantFuture])
                case .loop:
                    let round = (start.timeIntervalSinceReferenceDate / clock.length).rounded(.down) * clock.length
                    let later = (0...).lazy.flatMap { index in
                        starts.lazy.map {
                            Date(timeIntervalSinceReferenceDate: round + Double(index) * clock.length + $0)
                        }
                    }.drop { $0 <= start }
                    return CollectionOfOne(start).chained(to: later)
                }
            }
        }
    }

    extension Sequence {
        /// This, then another.
        fileprivate func chained(to next: some Sequence<Element>) -> AnySequence<Element> {
            AnySequence {
                var (first, then) = (makeIterator(), next.makeIterator())
                return AnyIterator { first.next() ?? then.next() }
            }
        }
    }

    /// A scene's pieces as SwiftUI draws them, worked out once for each composition.
    final class SceneCut {
        struct Piece {
            enum Drawing {
                /// Layers drawn again whenever they change, within an area of the scene when that's known.
                case again([Composition.Held], area: Rect?)
                /// A layer drawn once, at rest, and moved: how far it reaches from its anchor, in the scene's points.
                case moved(Layer, rest: Composition.Held, corner: Blink.Point, reach: Double)
            }
            let drawing: Drawing
            /// All of the scene, in stretches it changes in and ones it doesn't.
            let turns: [Turn]
        }
        struct Turn {
            let from: Moment
            let isChanging: Bool
        }

        /// How many views that change at the same time are still cheaper than one drawing of them all: measured with
        /// turning squares on a Mac.
        private static let mostAtOnce = 30
        /// How many drawings as big as the scene it's worth keeping.
        private static let mostWhole = 8

        private var kept: (token: Composition.Token, pieces: [Piece])?

        func pieces(of composition: Composition) -> [Piece] {
            if let kept, kept.token === composition.token { return kept.pieces }
            let pieces = Self.cut(composition)
            kept = (composition.token, pieces)
            return pieces
        }

        private static func cut(_ composition: Composition) -> [Piece] {
            let isGlass = { (layer: Layer) in
                layer.filters.contains { if case .glass = $0 { true } else { false } }
            }
            // Glass shows all that's behind it: they're drawn together.
            let hasGlass = composition.layers.contains { $0.contains(where: isGlass) }
            func whole() -> [Piece] {
                let all = composition.layers.map { Composition.Held(layer: $0) }
                return [again(all, nil, in: composition)]
            }
            guard !hasGlass else { return whole() }
            var pieces = composition.pieces { _ in true }
            let stretches = pieces.map { $0.isStill ? [] : composition.stretches(changing: $0.layers) }
            // Too many at once are one drawing; what covers all of the scene joins what's next to it that does.
            let isCrowded = atOnce(stretches) > mostAtOnce
            func layers(still: Bool) -> Int { pieces.reduce(0) { $0 + ($1.isStill == still ? $1.layers.count : 0) } }
            // With more changing than still, there's little to keep.
            if isCrowded, layers(still: false) > layers(still: true) { return whole() }
            pieces = pieces.reduce(into: []) { joined, next in
                if let last = joined.last, !last.isStill, !next.isStill,
                    isCrowded || last.area == nil && next.area == nil
                {
                    joined[joined.count - 1].layers += next.layers
                    joined[joined.count - 1].area = nil
                } else {
                    joined.append(next)
                }
            }
            guard pieces.count(where: { $0.area == nil }) <= mostWhole else { return whole() }
            return pieces.map { piece in
                guard !piece.isStill, piece.layers.count == 1, let held = piece.layers.first,
                    let rest = held.layer.atRest(during: composition.whole),
                    let reach = rest.area(during: composition.whole)
                else { return again(piece.layers, piece.area, in: composition) }
                return Piece(
                    drawing: .moved(
                        held.layer, rest: Composition.Held(layer: rest), corner: held.corner,
                        reach: reach.size.width.points / 2),
                    turns: turns(composition.stretches(changing: piece.layers), in: composition))
            }
        }

        private static func again(_ layers: [Composition.Held], _ area: Rect?, in composition: Composition) -> Piece {
            Piece(
                drawing: .again(layers, area: area),
                turns: turns(composition.stretches(changing: layers), in: composition))
        }

        /// The most that change at any one moment.
        private static func atOnce(_ stretches: [[ClosedRange<Moment>]]) -> Int {
            let all = stretches.flatMap(\.self)
            var edges: [(at: Moment, step: Int)] = all.map { ($0.lowerBound, 1) }
            edges += all.map { ($0.upperBound, -1) }
            // One that stops as another starts isn't there with it.
            edges.sort { $0.at == $1.at ? $0.step < $1.step : $0.at < $1.at }
            var (now, most) = (0, 0)
            for (_, step) in edges {
                now += step
                most = max(most, now)
            }
            return most
        }

        private static func turns(_ stretches: [ClosedRange<Moment>], in composition: Composition) -> [Turn] {
            var (turns, at) = ([Turn](), composition.whole.lowerBound)
            for stretch in stretches {
                if at < stretch.lowerBound { turns.append(Turn(from: at, isChanging: false)) }
                turns.append(Turn(from: stretch.lowerBound, isChanging: true))
                at = stretch.upperBound
            }
            if at < composition.whole.upperBound || turns.isEmpty { turns.append(Turn(from: at, isChanging: false)) }
            return turns
        }
    }
#endif
