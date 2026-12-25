extension Track where Value: Equatable {
    /// Values that all it is from one moment to another, both included, is between: those its moves then go from, bend
    /// towards and go to. None when it goes past them, as a spring does.
    package func values(from first: Moment, to last: Moment) -> [Value]? {
        var values: [Value] = []
        var (value, begins) = (start, Moment.start)
        for move in moves {
            let ends = begins + move.length
            // Over by the first, it's where it went; not begun by the last, it's where it was. One that takes no time is
            // made the moment it begins.
            guard begins < last || begins == last && move.length == .zero else { break }
            if first < ends {
                let through: [Value]
                switch move.route {
                case .straight: through = [value, move.to]
                case .through(let control): through = [value, control, move.to]
                case .smooth(let before, let after): through = [before.value, value, move.to, after.value]
                }
                let isSame = through.allSatisfy { $0 == value }
                if isSame || move.curve == .hold && last < ends {
                    values.append(value)
                } else {
                    guard move.curve.reach == 0...1 else { return nil }
                    if case .smooth = move.route { return nil }
                    values += through
                }
            }
            (value, begins) = (move.to, ends)
        }
        return values.isEmpty ? [value] : values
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
}
