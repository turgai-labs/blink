public import Blink

/// What a picture holds. Anything in one can be asked these, with nothing drawn: it's how what's in a picture is known
/// before a renderer has it, and what leaves out of the picture what can't be seen.
public protocol Pictured {
    var identity: Identity { get }
    /// A rectangle nothing it draws is outside of; none when it draws nothing.
    var reach: Rect? { get }
    /// A rectangle it covers altogether: nothing behind it shows there. Never more than it does cover, though it
    /// can be less; none when that isn't known.
    var cover: Rect? { get }
    /// Whether it's made from what's drawn behind it, and not only from what it holds.
    var readsBehind: Bool { get }
}

extension Picture.Rectangle: Pictured {
    public var reach: Rect? { Picture.reach(of: [.rectangle(self)]) }
    public var readsBehind: Bool { false }

    /// Filled with what's nowhere see-through, upright: all of it but its round corners.
    public var cover: Rect? {
        guard stroke == nil, opacity == .solid, rotation.sine == 0, rotation.cosine == 1, paint.isSolid else {
            return nil
        }
        let (width, height) = (size.width.points, size.height.points)
        // The biggest upright rectangle in one with round corners is in from each side by this much of the radius.
        let corner = min(radius.points, width / 2, height / 2) * (1 - 0.5.squareRoot())
        guard width > 2 * corner, height > 2 * corner else { return nil }
        return Rect(
            origin: Point(x: center.x - width / 2 + corner, y: center.y - height / 2 + corner),
            size: Size(width: Distance(clamping: width - 2 * corner), height: Distance(clamping: height - 2 * corner)))
    }
}

extension Picture.Paint {
    /// Whether it's nowhere see-through. A picture's own pixels aren't known, so it never is.
    var isSolid: Bool {
        switch self {
        case .color(let color): color.alpha == .solid
        case .gradient(let gradient): gradient.stops.allSatisfy { $0.color.alpha == .solid }
        case .picture: false
        }
    }
}

extension Picture.Text: Pictured {
    public var reach: Rect? { Picture.reach(of: [.text(self)]) }
    public var cover: Rect? { nil }
    public var readsBehind: Bool { false }
}

extension Picture.PaintedPath: Pictured {
    public var reach: Rect? { Picture.reach(of: [.path(self)]) }
    public var cover: Rect? { nil }
    public var readsBehind: Bool { false }
}

extension Picture.Masked: Pictured {
    public var reach: Rect? { Picture.reach(of: [.masked(self)]) }
    public var cover: Rect? { nil }
    public var readsBehind: Bool { false }
}

extension Picture.Filtered: Pictured {
    public var reach: Rect? { Picture.reach(of: [.filtered(self)]) }
    public var cover: Rect? { nil }
    public var readsBehind: Bool { filter.readsBehind }
}

extension Picture.Item: Pictured {
    public var reach: Rect? { Picture.reach(of: [self]) }
    public var cover: Rect? {
        if case .rectangle(let rectangle) = self { rectangle.cover } else { nil }
    }
}

extension Picture.Item {
    /// A point of it, known at once: where it's looked for under something before all it reaches is worked out.
    fileprivate var somewhere: Point? {
        switch self {
        case .rectangle(let rectangle): rectangle.center
        case .text(let text): text.center
        case .path(let path): path.path.start
        case .masked(let masked): masked.items.all.first?.somewhere
        case .filtered(let filtered): filtered.items.all.first?.somewhere
        }
    }
}

extension Rect {
    fileprivate func holds(_ point: Point) -> Bool {
        origin.x <= point.x && origin.y <= point.y && point.x <= origin.x + size.width.points
            && point.y <= origin.y + size.height.points
    }
    fileprivate var area: Double { size.width.points * size.height.points }
}

extension Picture {
    /// Items less those that can't be seen for what's in front of them: all an item draws is under something that
    /// covers it altogether, and nothing between the two is made from what's behind it. Within a room, when there's
    /// one: what's past its edges can't be seen either. What a mask or a filter holds is left out the same way, by what's
    /// in front of it there.
    static func uncovered(_ items: [Item], in room: Rect?) -> [Item] { skipping(items, in: room) ?? items }

    /// How many things that cover are looked under at once, the biggest of them: so many, however much a picture
    /// holds, so leaving things out never takes longer than drawing them would.
    private static var mostCovers: Int { 8 }

    /// The same, or none when nothing's left out: then the items are as they were, and nothing is made.
    private static func skipping(_ items: [Item], in room: Rect?) -> [Item]? {
        var covers: [Rect] = []
        /// The smallest of them, once there are as many as are looked under.
        var least = (place: 0, area: 0.0)
        // The items that stay, from the front, once the first has gone or changed.
        var seen: [Item]?
        for (place, item) in items.enumerated().reversed() {
            var kept: Item? = item
            var isSame = true
            if !covers.isEmpty, let point = item.somewhere, covers.contains(where: { $0.holds(point) }),
                let all = item.reach, let reach = room.map({ all.shared($0) }) ?? all,
                covers.contains(where: { $0.holds(reach) })
            {
                (kept, isSame) = (nil, false)
            } else {
                switch item {
                case .rectangle, .text, .path: break
                case .masked(let masked):
                    let (held, mask) = (skipping(masked.items.all, in: room), skipping(masked.mask.all, in: room))
                    if held != nil || mask != nil {
                        isSame = false
                        kept = .masked(
                            Masked(
                                identity: masked.identity, items: held ?? masked.items.all,
                                mask: mask ?? masked.mask.all))
                    }
                case .filtered(let filtered):
                    if let held = skipping(filtered.items.all, in: room) {
                        isSame = false
                        kept = .filtered(Filtered(identity: filtered.identity, items: held, filter: filtered.filter))
                    }
                }
                switch item {
                case .rectangle(let rectangle):
                    guard let cover = rectangle.cover?.inside(room) else { break }
                    if covers.count < mostCovers {
                        covers.append(cover)
                        if covers.count == mostCovers {
                            least = covers.indices.map { ($0, covers[$0].area) }.min { $0.1 < $1.1 } ?? least
                        }
                    } else if least.area < cover.area {
                        covers[least.place] = cover
                        least = covers.indices.map { ($0, covers[$0].area) }.min { $0.1 < $1.1 } ?? least
                    }
                case .text, .path: break
                case .masked, .filtered:
                    // What's behind it shows through it, whatever is in front of it.
                    if item.contains(where: { $0.readsBehind }) { covers = [] }
                }
            }
            if seen == nil, !isSame {
                // The first that's gone or changed: those in front of it are as they were.
                seen = Array(items[(place + 1)...].reversed())
            }
            if let kept { seen?.append(kept) }
        }
        return seen.map { $0.reversed() }
    }
}
