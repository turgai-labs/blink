extension Track where Value: Equatable {
    /// Goes through values that all it is from one moment to another, both included, is between: those its moves then go
    /// from, bend towards and go to, or the nearer values a straight move is between in the part of it asked of. False
    /// when it goes past them, as a spring does.
    private func visit(from first: Moment, to last: Moment, _ body: (Value) -> Void) -> Bool {
        var (value, begins, isAny) = (start, Moment.start, false)
        for move in moves {
            let ends = begins + move.length
            // Over by the first, it's where it went; not begun by the last, it's where it was. One that takes no time is
            // made the moment it begins.
            guard begins < last || begins == last && move.length == .zero else { break }
            if first < ends {
                isAny = true
                // Part of a move along a straight line that only goes one way: all it is then is between where it is
                // as that part begins and where it is as it ends.
                if begins < first || last < ends, case .straight = move.route, move.curve != .hold,
                    move.curve.reach == 0...1, move.curve.turns?.isEmpty == true, !stays(at: value, in: move)
                {
                    body(self.value(at: max(first, begins)))
                    body(self.value(at: min(last, ends)))
                    (value, begins) = (move.to, ends)
                    continue
                }
                body(value)
                if !stays(at: value, in: move), !(move.curve == .hold && last < ends) {
                    guard move.curve.reach == 0...1 else { return false }
                    switch move.route {
                    case .straight: break
                    case .through(let control): body(control)
                    case .smooth: return false
                    }
                    body(move.to)
                }
            }
            (value, begins) = (move.to, ends)
        }
        if !isAny { body(value) }
        return true
    }

    /// Whether a move from a value never leaves it.
    private func stays(at value: Value, in move: Move) -> Bool {
        guard move.to == value else { return false }
        return switch move.route {
        case .straight: true
        case .through(let control): control == value
        case .smooth(let before, let after): before.value == value && after.value == value
        }
    }

    /// Values that all it is from one moment to another is between; none when it goes past them.
    package func values(from first: Moment, to last: Moment) -> [Value]? {
        var values: [Value] = []
        return visit(from: first, to: last) { values.append($0) } ? values : nil
    }

    /// The one value it has all the way from one moment to another; none when it has more, or may.
    package func constant(from first: Moment, to last: Moment) -> Value? {
        var (one, isOne) = (Value?.none, true)
        let isKnown = visit(from: first, to: last) { value in
            if let one { isOne = isOne && one == value } else { one = value }
        }
        return isKnown && isOne ? one : nil
    }
}

extension Animated {
    /// Whether it may change from one moment to another, for a value that can't be compared: whether a move is under way,
    /// or a hold ends.
    package func mayChange(from first: Moment, to last: Moment) -> Bool {
        switch self {
        case .constant: return false
        case .input, .derived: return true
        case .track(let track):
            var begins = Moment.start
            for move in track.moves {
                let ends = begins + move.length
                let isOver = ends < first || ends == first
                if !isOver, move.curve == .hold ? !(last < ends) : begins < last { return true }
                // One that takes no time jumps as it begins.
                if move.length == .zero, first < begins, !(last < begins) { return true }
                begins = ends
            }
            return false
        }
    }
}

extension Animated where Value: Equatable {
    /// Values that all it is from one moment to another is between; none when that isn't known, as of a function or a
    /// value given with each frame.
    package func values(from first: Moment, to last: Moment) -> [Value]? {
        switch self {
        case .constant(let value): [value]
        case .track(let track): track.values(from: first, to: last)
        case .input, .derived: nil
        }
    }

    /// The one value it has all the way from one moment to another; none when it has more, or that isn't known.
    package func constant(from first: Moment, to last: Moment) -> Value? {
        switch self {
        case .constant(let value): value
        case .track(let track): track.constant(from: first, to: last)
        case .input, .derived: nil
        }
    }
}
