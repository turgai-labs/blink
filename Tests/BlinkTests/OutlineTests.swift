import Blink
import BlinkLayout
import Foundation
import Testing

/// Outlines blend as any other value: one at 0, the other at 1, itself with itself, and nothing jumps between.
struct OutlineTests {
    static var frame: Size { Size(width: 200, height: 100) }
    static func path(_ data: String) -> Outline {
        .path { Path(data, in: Size(width: 100, height: 100)).path(in: $0) }
    }
    static var star: Outline {
        path("M50 5L61 39L97 39L68 60L79 95L50 74L21 95L32 60L3 39L39 39Z")
    }
    static var heart: Outline { path("M50 90C10 60 0 40 10 20C20 5 45 10 50 30C55 10 80 5 90 20C100 40 90 60 50 90Z") }
    static var bars: Outline { path("M20 10H40V90H20ZM60 10H80V90H60Z") }
    /// A square with a square hole, drawn the other way round.
    static var ring: Outline { path("M10 10H90V90H10ZM40 40V60H60V40Z") }
    static var outlines: [Outline] {
        [.rect(cornerRadius: 0), .rect(cornerRadius: 12), .rect(cornerRadius: 1000), .circle, star, heart, bars, ring]
    }

    /// Each piece of an outline as points along it.
    static func pieces(_ outline: Outline, in frame: Size = frame) -> [[Point]] {
        let path = outline.path(in: frame)
        var pieces = [[path.start]]
        func add(_ steps: Int = 32, _ point: (Double) -> Point) {
            for step in 1...steps { pieces[pieces.count - 1].append(point(Double(step) / Double(steps))) }
        }
        for segment in path.segments {
            let from = pieces[pieces.count - 1].last!
            func mix(_ a: Point, _ b: Point, _ t: Double) -> Point { Point.interpolate(a, b, t) }
            switch segment {
            case .move(let to): pieces.append([to])
            case .line(let to): add { mix(from, to, $0) }
            case .quadratic(let c, let to): add { mix(mix(from, c, $0), mix(c, to, $0), $0) }
            case .cubic(let c, let d, let to):
                add { t in
                    let (a, b, e) = (mix(from, c, t), mix(c, d, t), mix(d, to, t))
                    return mix(mix(a, b, t), mix(b, e, t), t)
                }
            case .close:
                let start = pieces[pieces.count - 1][0]
                add { mix(from, start, $0) }
            }
        }
        return pieces.filter { $0.count > 1 }
    }
    static func area(_ piece: [Point]) -> Double {
        piece.indices.reduce(0) { sum, index in
            let (a, b) = (piece[index], piece[(index + 1) % piece.count])
            return sum + (a.x * b.y - b.x * a.y) / 2
        }
    }
    static func filled(_ outline: Outline) -> Double { abs(pieces(outline).map(area).reduce(0, +)) }
    /// How far the point of one furthest from the other is from it.
    static func furthest(_ a: [Point], _ b: [Point]) -> Double {
        func distance(_ p: Point, _ q: Point) -> Double {
            let (x, y) = (p.x - q.x, p.y - q.y)
            return (x * x + y * y).squareRoot()
        }
        return a.map { p in b.map { distance(p, $0) }.min() ?? 0 }.max() ?? 0
    }
    static func gap(_ a: Outline, _ b: Outline) -> Double {
        let (a, b) = (pieces(a).flatMap { $0 }, pieces(b).flatMap { $0 })
        return max(furthest(a, b), furthest(b, a))
    }

    @Test func aBlendIsOneOutlineAtZeroAndTheOtherAtOne() {
        for (from, to) in Self.outlines.flatMap({ from in Self.outlines.map { (from, $0) } }) {
            #expect(Self.gap(.interpolate(from, to, 0), from) == 0)
            #expect(Self.gap(.interpolate(from, to, 1), to) == 0)
        }
    }

    @Test func anOutlineBlendedWithItselfIsItself() {
        for outline in Self.outlines { #expect(Self.gap(.interpolate(outline, outline, 0.3), outline) < 1e-9) }
    }

    /// Just off either end it looks as it does at the end: cutting and pairing change nothing that's drawn. What a
    /// piece with no pair grows from is a point, so only what's filled is compared.
    @Test func nothingJumpsAtEitherEnd() {
        for (from, to) in Self.outlines.flatMap({ from in Self.outlines.map { (from, $0) } }) {
            #expect(abs(Self.filled(.interpolate(from, to, 1e-6)) - Self.filled(from)) < 6)
            #expect(abs(Self.filled(.interpolate(from, to, 1 - 1e-6)) - Self.filled(to)) < 6)
        }
        #expect(Self.gap(.interpolate(Self.star, Self.heart, 1e-6), Self.star) < 1.5)
    }

    /// Rectangles, capsules and circles are one family: a blend of two is a third, exactly.
    @Test func roundedRectanglesStayOnes() {
        let blended = Outline.interpolate(.circle, .rect(cornerRadius: 10), 0.5)
        guard case .rect(let origin, let size, let radius) = blended.geometry(in: Self.frame) else {
            Issue.record("a path")
            return
        }
        #expect(origin == Point(x: 25, y: 0) && size == Size(width: 150, height: 100) && radius.points == 30)
    }

    /// Pieces pair with pieces and holes with holes; one with no pair grows from its middle.
    @Test func piecesPairWithPiecesLikeThem() {
        let split = Outline.interpolate(.rect(cornerRadius: 0), Self.bars, 0.5)
        #expect(Self.pieces(split).count == 2)
        let areas = Self.pieces(.interpolate(Self.ring, .rect(cornerRadius: 0), 0.5)).map(Self.area)
        #expect(areas.count == 2 && areas[0] * areas[1] < 0)
        // The hole is half as wide as it was, and so a quarter of its area: 20 by 20 at first.
        #expect(abs(abs(areas[1]) - 100) < 1)
    }

    /// A round piece doesn't turn on its way to a square one: halfway it's still the same left and right, and above and
    /// below, though its top is in the middle of the square's edge.
    @Test func aRoundPieceDoesNotTwist() {
        let round = Self.path("M50 5A45 45 0 1 1 50 95A45 45 0 1 1 50 5Z")
        let points: [Point] = Self.pieces(.interpolate(round, .rect(cornerRadius: 0), 0.5)).flatMap { $0 }
        #expect(Self.furthest(points, points.map { Point(x: 200 - $0.x, y: $0.y) }) < 2.5)
        #expect(Self.furthest(points, points.map { Point(x: $0.x, y: 100 - $0.y) }) < 2.5)
    }

    /// It's any property's kind of value: a track of outlines, and one blended into another.
    @Test func outlinesMoveAsAnyValueDoes() {
        let track = Animated.track(Track(Outline.circle).move(to: .rect(cornerRadius: 10), over: .seconds(2), .linear))
        #expect(Self.gap(track.value(at: .seconds(1), .none), .interpolate(.circle, .rect(cornerRadius: 10), 0.5)) == 0)
        let crossing = Animated.constant(Self.star).blending(
            to: .constant(Self.heart), by: .track(Track(0).move(to: 1, over: .seconds(1), .linear)))
        #expect(Self.gap(crossing.value(at: .seconds(1), .none), Self.heart) == 0)
    }

    /// Matched before it's drawn, a move is what matching it in every frame makes of it.
    @Test func matchedOnceAMoveIsAsItWasInAFrameOfOneSize() {
        for from in Self.outlines {
            for to in Self.outlines {
                let track = Track(from).slowInOut(to: to, over: .seconds(1))
                let matched = track.matched(in: .constant(Self.frame))
                for moment in [0, 0.001, 0.3, 0.5, 0.9, 1].map(Moment.seconds) {
                    let (one, other) = (Self.pieces(track.value(at: moment)), Self.pieces(matched.value(at: moment)))
                    #expect(one.map { $0.count } == other.map { $0.count })
                    #expect(Self.farthest(one, other) < 1e-6)
                }
            }
        }
    }

    /// Matched halfway, at another size than it starts or ends at, each shape is still whole there, and nothing jumps.
    @Test func matchedOnceAMoveIsBothItsShapesInAFrameThatChanges() {
        let size = Track(Size(width: 60, height: 60)).linear(to: Size(width: 400, height: 150), over: .seconds(1))
        for from in Self.outlines {
            for to in Self.outlines {
                let matched = Track(from).linear(to: to, over: .seconds(1)).matched(in: .track(size))
                func drawn(_ seconds: Double) -> [[Point]] {
                    Self.pieces(matched.value(at: .seconds(seconds)), in: size.value(at: .seconds(seconds)))
                }
                let (start, end) = (Self.pieces(from, in: size.start), Self.pieces(to, in: size.end))
                #expect(Self.furthest(start.flatMap { $0 }, drawn(1e-6).flatMap { $0 }) < 7)
                #expect(Self.furthest(end.flatMap { $0 }, drawn(1 - 1e-6).flatMap { $0 }) < 7)
                for step in 1..<98 {
                    let (one, next) = (drawn(Double(step) / 100), drawn(Double(step + 1) / 100))
                    #expect(one.map { $0.count } == next.map { $0.count })
                    #expect(Self.farthest(one, next) < 12)
                }
            }
        }
    }

    /// How far apart two outlines' points are at most, point by point.
    static func farthest(_ a: [[Point]], _ b: [[Point]]) -> Double {
        zip(a.joined(), b.joined()).map { hypot($0.x - $1.x, $0.y - $1.y) }.max() ?? 0
    }
    /// Sharp and rounded rectangles are alike too, and blended point by point are the rectangle between them.
    @Test func rectanglesAreAlike() {
        let frame = Size(width: 100, height: 60)
        let (sharp, round) = (Outline.rect(cornerRadius: 0), Outline.rect(cornerRadius: 20))
        let ends = Outline.alike(sharp, round, in: frame)
        let halfway = Outline.interpolate(
            Outline.path { _ in ends.from }, Outline.path { _ in ends.to }, 0.5
        ).path(in: frame)
        #expect(Layer.Path(halfway) == Layer.Path(Outline.rect(cornerRadius: 10).path(in: frame)))
    }
}
