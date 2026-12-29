public import Blink

/// A thing's life, known from the scene ahead of drawing it. At any moment a thing is nothing, or an item of the
/// picture: nothing while it's outside a run it's in, faded out, scaled to nothing or painted clear. It comes where
/// that stops being so and goes where it is so again, and what changes of it meanwhile changes inside that life: a
/// value that moves while there's nothing isn't a change of anything.
///
/// What can't be known ahead, a function, a value given with each frame, time that's held or eased, may be there and may
/// change at any moment: a life can say too much, never too little.
extension Layer {
    /// One stretch a thing is there for, and what happens to it meanwhile.
    public struct Life: Hashable, Sendable {
        /// The moment it comes.
        public let from: Moment
        /// The moment it goes; none when it's there to the end of the scene.
        public let until: Moment?
        /// What happens to it while it's there, in order and apart.
        public let changes: [Changed]

        /// Whether a moment is in it.
        public func holds(_ moment: Moment) -> Bool { !(moment < from) && until.map { moment < $0 } ?? true }
    }

    /// A stretch of a life something changes in, from a moment to another; or the one moment it jumps at, from what it
    /// was just before to what it is from then on, when the two are the same moment.
    public struct Changed: Hashable, Sendable {
        public let from: Moment
        public let until: Moment
        public let kind: Kind

        /// Whether it happens between two moments: something is at the later what it wasn't at the earlier.
        public func isBetween(_ earlier: Moment, and later: Moment) -> Bool {
            from == until ? earlier < from && !(later < from) : from < later && earlier < until
        }

        public enum Kind: Hashable, Sendable {
            /// The same drawing, somewhere else: its place, its turn, its scale or how opaque it is.
            case moved
            /// Its drawing isn't the same: its colour, outline, size or words, or something it holds.
            case redrawn
        }
    }

    /// Its lives in a stretch of the scene, in order and apart, given the timing of what holds it.
    package func lives(during whole: ClosedRange<Moment>, on timing: Timing = .scene) -> [Life] {
        // Between two of the moments anything of it may start or stop at, it's one thing all through.
        var cuts = [whole.lowerBound]
        for moment in moments(on: timing).sorted() where cuts[cuts.count - 1] < moment && moment < whole.upperBound {
            cuts.append(moment)
        }
        cuts.append(whole.upperBound)
        let instant = Duration(attoseconds: 1)
        var (lives, open): ([Life], (from: Moment, changes: [Changed])?) = ([], nil)
        for (from, until) in zip(cuts, cuts.dropFirst()) {
            // Read to the instant before the next, which is the next stretch's.
            let stretch = from...max(from, until.advanced(by: .zero - instant))
            guard !isUnseen(during: stretch, on: timing) else {
                if let life = open { lives.append(Life(from: life.from, until: from, changes: life.changes)) }
                open = nil
                continue
            }
            func kind(during stretch: ClosedRange<Moment>) -> Changed.Kind? {
                switch change(during: stretch, on: timing) {
                case .none: nil
                case .moved: .moved
                case .redrawn: .redrawn
                }
            }
            var life = open ?? (from, [])
            // It may jump at this moment. Where a change runs up to it, that change's last instant reads as one too, so
            // only a jump that's more than it counts: redrawn, as something that only moved stops.
            if open != nil, let jump = kind(during: from.advanced(by: .zero - instant)...from) {
                let ending = life.changes.last.flatMap { $0.until == from ? $0.kind : nil }
                if ending == nil || (ending == .moved && jump == .redrawn) {
                    life.changes.append(Changed(from: from, until: from, kind: jump))
                }
            }
            let kind = kind(during: stretch)
            if let kind {
                if let last = life.changes.last, last.until == from, last.from < from, last.kind == kind {
                    life.changes[life.changes.count - 1] = Changed(from: last.from, until: until, kind: kind)
                } else {
                    life.changes.append(Changed(from: from, until: until, kind: kind))
                }
            }
            open = life
        }
        if let life = open { lives.append(Life(from: life.from, until: nil, changes: life.changes)) }
        return lives
    }

    /// The stretches of the scene it doesn't hold what it holds the same way all through, in order and apart: where
    /// it moves, turns, scales, fades or resizes, or a run it's in opens or closes.
    package func unsettled(during whole: ClosedRange<Moment>, on timing: Timing = .scene) -> [ClosedRange<Moment>] {
        var cuts = [whole.lowerBound]
        for moment in moments(on: timing).sorted() where cuts[cuts.count - 1] < moment && moment < whole.upperBound {
            cuts.append(moment)
        }
        cuts.append(whole.upperBound)
        let instant = Duration(attoseconds: 1)
        var stretches: [ClosedRange<Moment>] = []
        for (from, until) in zip(cuts, cuts.dropFirst()) {
            // Up to this moment and from it on, as it may jump there too.
            let before = max(whole.lowerBound, from.advanced(by: .zero - instant))
            guard !holdsStill(during: before...max(from, until.advanced(by: .zero - instant)), on: timing) else {
                continue
            }
            if let last = stretches.last, last.upperBound == from {
                stretches[stretches.count - 1] = last.lowerBound...until
            } else {
                stretches.append(from...until)
            }
        }
        return stretches
    }

    /// The moments of the scene anything of it, or of what it holds, may start or stop being as it is: where a run
    /// it's in opens or closes, and where a value of its own starts, stops or turns. None for what isn't known ahead,
    /// which a stretch then says of all through.
    private func moments(on holder: Timing) -> [Moment] {
        var moments: [Moment] = []
        var timing = holder
        for window in windows.reversed() {
            guard let shift = timing.shift else { break }
            moments += window.showing.jumps.map { $0.advanced(by: shift.sinceStart) }
            timing = timing.inside(window)
        }
        guard let shift = timing.shift else { return moments }
        func add(_ changes: Changes) { moments += changes.moments.map { $0.advanced(by: shift.sinceStart) } }
        func add<Value>(_ animated: Animated<Value>) { add(animated.changes) }
        func add<Value>(_ course: Course<Value>) { if case .own(let animated) = course.storage { add(animated) } }
        func add(_ coat: Drawn.Coat) {
            switch coat.paint {
            case .color(let color): add(color)
            case .gradient(let gradient): for stop in gradient.stops { add(stop.color) }
            case .picture: break
            }
            if let stroke = coat.stroke {
                add(stroke.width)
                add(stroke.trim.from)
                add(stroke.trim.to)
            }
        }
        add(position)
        add(anchor)
        add(size)
        add(scale)
        add(rotation)
        add(opacity)
        for filter in filters {
            switch filter {
            case .blur(let radius): add(radius)
            case .shadow(let color, let radius, _):
                add(color)
                add(radius)
            case .glass, .whole: break
            }
        }
        switch content {
        case .shape(let shape):
            add(shape.outline)
            for coat in shape.coats { add(coat) }
        case .line(let line):
            add(line.coat)
            if let arrows = line.arrows { add(arrows.size) }
            for point in line.points { add(point) }
        case .text(let text):
            add(text.color)
            if let reveal = text.reveal { add(reveal.fraction) }
            if let path = text.path { add(path.start) }
        case .group(let layers): for layer in layers { moments += layer.moments(on: timing) }
        case .masked(let layers, let mask): for layer in layers + mask { moments += layer.moments(on: timing) }
        }
        return moments
    }
}

extension Composition {
    /// Several things' lives as the stretches any of them is there for, in order and apart; one that's there to the
    /// end, until `end`.
    package static func joined(_ lives: [Layer.Life], until end: Moment) -> [ClosedRange<Moment>] {
        var all: [ClosedRange<Moment>] = []
        for life in lives.sorted(by: { $0.from < $1.from }) {
            let until = life.until ?? end
            if let last = all.last, !(last.upperBound < life.from) {
                all[all.count - 1] = last.lowerBound...max(last.upperBound, until)
            } else {
                all.append(life.from...until)
            }
        }
        return all
    }

    /// The stretches of the scene something of it lives in, in order and apart: all of it for a scene with a
    /// background, none for one where nothing ever does. What holds a scene's drawing in something of its own goes by it
    /// to have nothing of that while there's nothing to see.
    public var shown: [ClosedRange<Moment>] {
        guard scene.background.alpha == .unseen else { return [whole] }
        return Self.joined(layers.flatMap { $0.lives(during: whole) }, until: whole.upperBound)
    }

    /// The lives of everything in the scene, by what it is: gathered from the scene, ahead of drawing any of it. What's
    /// held lives only while what holds it does.
    public func lives() -> [Identity: [Layer.Life]] { lives(less: [:]) }

    /// When everything in the scene can be seen, by what it is: its lives, less where it's all behind something solid,
    /// or what holds it is. What holds only things that can't be seen can't be either.
    public var seen: [Identity: [Layer.Life]] { lives(less: covered.things) }

    private func lives(less gone: [Identity: [ClosedRange<Moment>]]) -> [Identity: [Layer.Life]] {
        var lives: [Identity: [Layer.Life]] = [:]
        func gather(_ layers: [Layer], on timing: Timing, inside holder: [Layer.Life]?) {
            for layer in layers {
                let all = layer.lives(during: whole, on: timing)
                var own = holder.map { holder in all.flatMap { life in holder.compactMap { life.inside($0) } } } ?? all
                if let gone = gone[layer.identity] {
                    own = own.flatMap { $0.outside(gone, until: whole.upperBound) }
                }
                lives[layer.identity] = own
                switch layer.content {
                case .group(let held): gather(held, on: layer.own(timing), inside: own)
                case .masked(let held, let mask): gather(held + mask, on: layer.own(timing), inside: own)
                case .text, .line, .shape: break
                }
            }
        }
        gather(layers, on: .scene, inside: nil)
        guard !gone.isEmpty else { return lives }
        // What holds only things that are nothing is nothing too.
        func settle(_ layers: [Layer]) -> [Layer.Life] {
            layers.flatMap { layer -> [Layer.Life] in
                guard case .group(let held) = layer.content else { return lives[layer.identity] ?? [] }
                let inside = Self.joined(settle(held), until: whole.upperBound).map {
                    Layer.Life(
                        from: $0.lowerBound, until: $0.upperBound < whole.upperBound ? $0.upperBound : nil, changes: [])
                }
                let own = (lives[layer.identity] ?? []).flatMap { life in
                    inside.compactMap { life.inside($0) }
                }
                lives[layer.identity] = own
                return own
            }
        }
        _ = settle(layers)
        return lives
    }
}

extension Layer.Life {
    /// What's left of it outside some stretches, in order and apart.
    fileprivate func outside(_ gone: [ClosedRange<Moment>], until end: Moment) -> [Layer.Life] {
        var (left, start): ([Layer.Life], Moment?) = ([], from)
        for stretch in gone.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            guard let from = start, until.map({ stretch.lowerBound < $0 }) ?? true else { break }
            if from < stretch.lowerBound {
                left += [inside(Layer.Life(from: from, until: stretch.lowerBound, changes: []))].compactMap { $0 }
            }
            start = (until ?? end) > stretch.upperBound ? max(from, stretch.upperBound) : nil
        }
        if let from = start { left += [inside(Layer.Life(from: from, until: until, changes: []))].compactMap { $0 } }
        return left
    }

    /// As much of it as is inside another, with what changes then; none when they never are at once.
    fileprivate func inside(_ other: Layer.Life) -> Layer.Life? {
        let from = max(from, other.from)
        let until: Moment? =
            switch (until, other.until) {
            case (let a?, let b?): min(a, b)
            case (let a?, nil): a
            case (nil, let b): b
            }
        if let until, !(from < until) { return nil }
        let changes = changes.compactMap { change -> Layer.Changed? in
            let (start, end) = (max(change.from, from), until.map { min(change.until, $0) } ?? change.until)
            if change.from == change.until { return start == end && (until.map { start < $0 } ?? true) ? change : nil }
            return start < end ? Layer.Changed(from: start, until: end, kind: change.kind) : nil
        }
        return Layer.Life(from: from, until: until, changes: changes)
    }
}
