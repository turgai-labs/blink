public import Blink

extension Picture {
    /// The smallest upright box around some points; none of none.
    static func box(around points: [Point]) -> Rect? {
        guard let first = points.first else { return nil }
        var (left, top, right, bottom) = (first.x, first.y, first.x, first.y)
        for point in points {
            (left, top) = (min(left, point.x), min(top, point.y))
            (right, bottom) = (max(right, point.x), max(bottom, point.y))
        }
        return Rect(
            origin: Point(x: left, y: top),
            size: Size(width: Distance(clamping: right - left), height: Distance(clamping: bottom - top)))
    }

    /// A box's four corners, clockwise as the page has it.
    static func corners(of box: Rect) -> [Point] {
        let (left, top) = (box.origin.x, box.origin.y)
        let (right, bottom) = (left + box.size.width.points, top + box.size.height.points)
        return [Point(x: left, y: top), Point(x: right, y: top), Point(x: right, y: bottom), Point(x: left, y: bottom)]
    }

    /// A path's outline as corners in order, its curves as the short straight pieces a path is measured by; none when
    /// it's more than one outline, as a ring is.
    static func corners(of path: Layer.Path) -> [Point]? {
        guard !path.segments.contains(where: { if case .move = $0 { true } else { false } }) else { return nil }
        var corners = [path.start] + path.pieces.map { $0.1 }
        if corners.count > 1, corners[corners.count - 1] == corners[0] { corners.removeLast() }
        return corners.count > 2 ? corners : nil
    }
}
