public import Blink

/// A scene's pictures one after another, each made from the last: only what the scene says may have changed between
/// their two moments is worked out again, and the rest is the last picture's own. What the scene can't say ahead, a
/// function or a value given with each frame, is worked out every time. The pictures are the ones the composition
/// makes of each moment by itself.
extension Composition {
    public struct Pictures {
        private let composition: Composition
        /// What's known of every layer ahead, and what each was in the last picture.
        private var memory: Picture.Memory

        fileprivate init(_ composition: Composition) {
            self.composition = composition
            var (lives, unsettled): ([ObjectIdentifier: [Layer.Life]], [ObjectIdentifier: [ClosedRange<Moment>]])
            (lives, unsettled) = ([:], [:])
            func gather(_ layers: [Layer], on timing: Timing) {
                for layer in layers {
                    lives[layer.key] = layer.lives(during: composition.whole, on: timing)
                    // Only what a group holds is in the list its holder's is in: a mask's and a filter's are apart.
                    if case .group(let held) = layer.content {
                        unsettled[layer.key] = layer.unsettled(during: composition.whole, on: timing)
                        gather(held, on: layer.own(timing))
                    }
                }
            }
            gather(composition.layers, on: .scene)
            // What a layer holds that's behind something at some time: where one of those comes out or goes behind,
            // the layer isn't what it was.
            var behind: [ObjectIdentifier: [ObjectIdentifier]] = [:]
            func find(_ layers: [Layer]) -> [ObjectIdentifier] {
                layers.flatMap { layer -> [ObjectIdentifier] in
                    var inside: [ObjectIdentifier] = []
                    switch layer.content {
                    case .group(let held): inside = find(held)
                    case .masked(let held, let mask): inside = find(held) + find(mask)
                    case .text, .line, .shape: break
                    }
                    if !inside.isEmpty { behind[layer.key] = inside }
                    return composition.covered.layers[layer.key] == nil ? inside : inside + [layer.key]
                }
            }
            if !composition.covered.isEmpty { _ = find(composition.layers) }
            memory = Picture.Memory(lives: lives, unsettled: unsettled, covered: composition.covered, behind: behind)
        }

        /// The scene at a moment, ready to draw.
        public mutating func picture(at moment: Moment, _ inputs: Inputs = .none) -> Picture {
            var evaluation = Evaluation(in: composition.space, inputs, less: composition.covered)
            memory.turn(to: moment)
            let items = Picture.items(composition.layers, at: moment, &evaluation, remembering: &memory)
            memory.last = items
            return Picture(size: composition.scene.size, background: composition.scene.background, items: items)
        }

        /// The scene at a frame.
        public mutating func picture(at frame: Frame, _ inputs: Inputs = .none) -> Picture {
            picture(at: composition.scene.rate.moment(of: frame), inputs)
        }
    }

    /// Its pictures one after another, each made from the last.
    public func pictures() -> Pictures { Pictures(self) }
}

extension Picture {
    /// What's remembered from one picture to the next: what the scene says of every layer ahead, and where each layer's
    /// items were in the last picture's list.
    struct Memory {
        /// Each layer's lives, with what changes in them and in all it holds.
        let lives: [ObjectIdentifier: [Layer.Life]]
        /// Where each group doesn't hold what it holds the same way all through.
        let unsettled: [ObjectIdentifier: [ClosedRange<Moment>]]
        /// The last picture's items, and where each layer's were in them.
        var last: [Item] = []
        private var places: [ObjectIdentifier: Range<Int>] = [:]
        /// Where each layer's are in the list being made.
        var made: [ObjectIdentifier: Range<Int>] = [:]
        /// When each layer is behind something, and for each layer the layers it holds that ever are.
        let covered: Composition.Covered
        let behind: [ObjectIdentifier: [ObjectIdentifier]]
        /// What each thing that's drawn itself is, in its own space: its own to keep while nothing of it is drawn anew.
        /// With the moment that's known of.
        private struct Own {
            var items: [Item]
            var moment: Moment
        }
        private var own: [ObjectIdentifier: Own] = [:]
        /// The last picture's moment and this one's, the earlier first; none before the first picture.
        private var between: (from: Moment, to: Moment)?
        private var moment: Moment?

        init(
            lives: [ObjectIdentifier: [Layer.Life]], unsettled: [ObjectIdentifier: [ClosedRange<Moment>]],
            covered: Composition.Covered, behind: [ObjectIdentifier: [ObjectIdentifier]]
        ) {
            (self.lives, self.unsettled, self.covered, self.behind) = (lives, unsettled, covered, behind)
        }

        /// Starts a picture at a moment: what was made for the last is what's remembered now.
        mutating func turn(to next: Moment) {
            between = moment.map { (min($0, next), max($0, next)) }
            moment = next
            places = made
            made.removeAll(keepingCapacity: true)
        }

        /// A layer's items in the last picture, when it's now exactly what it was then, by its lives: nothing at both
        /// moments with no life between them, or in one life at both with nothing changing in between.
        func same(_ layer: Layer) -> ArraySlice<Item>? {
            guard let between, let lives = lives[layer.key], let place = places[layer.key] else { return nil }
            let (from, to) = between
            // Something it holds is behind something at one of the two moments and not at the other.
            if let inside = behind[layer.key],
                inside.contains(where: { covered.holds($0, at: from) != covered.holds($0, at: to) })
            {
                return nil
            }
            if let life = lives.first(where: { $0.holds(from) }) {
                guard life.holds(to), !life.changes.contains(where: { $0.isBetween(from, and: to) }) else { return nil }
            } else if lives.contains(where: { !(to < $0.from) && ($0.until.map { from < $0 } ?? true) }) {
                return nil
            }
            return last[place]
        }

        /// What a thing that's drawn itself is, in its own space, when what's kept of it is that still: in one life from
        /// the moment that's known of to this one, with nothing of it drawn anew in between. It may have moved, turned,
        /// scaled or faded: that's where it is, not what it is.
        func content(of layer: Layer) -> [Item]? {
            guard let now = moment, let lives = lives[layer.key], let kept = own[layer.key] else { return nil }
            let (from, to) = (min(kept.moment, now), max(kept.moment, now))
            guard let life = lives.first(where: { $0.holds(from) }), life.holds(to),
                !life.changes.contains(where: { $0.kind == .redrawn && $0.isBetween(from, and: to) })
            else { return nil }
            return kept.items
        }

        /// Keeps what a thing is, as known of this moment: its outlines too, while it's what was kept already.
        mutating func keep(_ items: [Item], of layer: Layer) {
            guard let now = moment else { return }
            if let kept = own[layer.key], kept.items == items {
                own[layer.key]?.moment = now
            } else {
                own[layer.key] = Own(items: items, moment: now)
            }
        }

        /// Whether a group holds what it holds now as it did in the last picture.
        func holdsStill(_ layer: Layer) -> Bool {
            guard let between, let unsettled = unsettled[layer.key] else { return false }
            return !unsettled.contains { $0.lowerBound < between.to && between.from < $0.upperBound }
                && !unsettled.contains { $0.lowerBound == between.to || $0.lowerBound == between.from }
        }
    }
}
