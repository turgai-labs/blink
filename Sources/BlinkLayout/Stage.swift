/// What draws pictures: the one thing that does. Elements describe, a picture holds what's seen of them at a moment as
/// plain values, and an output draws those, each kind in its own way. What it keeps to draw an item with, a texture or
/// a layer, owns itself; when that's made and dropped isn't the output's to decide.
///
/// One requirement for each kind of item a picture has: a new kind is one more, which every output then has to meet.
public protocol Output: ~Copyable {
    /// What it keeps for one item from one picture to the next. It frees what it holds when it's dropped.
    associatedtype Kept: ~Copyable
    associatedtype Failure: Error

    /// Starts a picture: nothing of the last one left, then its background. What's kept for items the picture no
    /// longer has is dropped right after.
    mutating func start(_ picture: Picture) throws(Failure)

    /// Whether all it drew of the last picture is still there to see, so that the same picture again needs nothing
    /// drawn: so for what keeps what it drew, not for what's handed something new to draw on each time.
    var stillShowsLast: Bool { get }

    /// Ends a picture, however drawing it went: what it only used to draw with, and the next may not, goes here.
    mutating func finish()

    // What's kept for an item is lent for as long as drawing it takes: none when the item has just come into the
    // picture, or keeps nothing. With it, what the stage found of the item against the last picture: an output is
    // told what's new, what changed and from what, what only moved, and what didn't, and compares nothing itself. An item that holds
    // others has the stage draw them.

    mutating func draw(_ box: Picture.Rectangle, _ difference: Picture.Difference, with kept: inout Kept?)
        throws(Failure)
    mutating func draw(_ text: Picture.Text, _ difference: Picture.Difference, with kept: inout Kept?) throws(Failure)
    mutating func draw(_ path: Picture.PaintedPath, _ difference: Picture.Difference, with kept: inout Kept?)
        throws(Failure)
    mutating func draw(
        _ masked: Picture.Masked, _ difference: Picture.Difference, with kept: inout Kept?,
        on stage: inout Stage<Self>.Held)
        throws(Failure)
    mutating func draw(
        _ filtered: Picture.Filtered, _ difference: Picture.Difference, with kept: inout Kept?,
        on stage: inout Stage<Self>.Held)
        throws(Failure)
}

extension Picture {
    /// What an item is against the last picture drawn: the stage compares, so that what draws needn't.
    public enum Difference: Sendable {
        /// It wasn't in the last picture.
        case new
        /// It was, as something else: the item it was.
        case changed(from: Item)
        /// It was, the same thing by itself, somewhere else: moved, scaled, turned or as opaque as it wasn't. What
        /// keeps what it drew of it has only to place that.
        case moved(from: Item)
        /// It was, exactly as it is.
        case same

        /// What it was in the last picture, given what it is now; none when it wasn't there.
        public func before(_ item: Item) -> Item? {
            switch self {
            case .new: nil
            case .changed(let from), .moved(let from): from
            case .same: item
            }
        }
    }
}

/// Where pictures are drawn, one after another, on one output. A thing is kept exactly as long as it's seen: what an
/// output keeps for an item is there while the item is in the picture, and dropped with the first picture it isn't
/// in, whatever was or wasn't drawn. Dropping the stage drops the output and all that's kept.
public struct Stage<O: Output & ~Copyable>: ~Copyable {
    /// Reached through a token for showing, and nowhere else.
    var output: O
    private var held = Held()

    public init(_ output: consuming O) { self.output = output }

    /// The last picture drawn all through.
    private var last: Picture?

    /// Draws the next picture of several in a row: nothing, when it's the last one again and the output still shows
    /// that.
    mutating func draw(next picture: Picture) throws(O.Failure) {
        if picture == last, output.stillShowsLast { return }
        try draw(picture)
    }

    /// Draws a picture. Asked for through a token for showing: `withEffect(Showing(), by: &stage)`.
    mutating func draw(_ picture: Picture) throws(O.Failure) {
        let isAfterWhole = last != nil
        last = nil
        try output.start(picture)
        defer { output.finish() }
        // What the picture no longer has goes once it's started, so an output that gathers its changes has these too.
        held.show(picture, after: isAfterWhole)
        try held.draw(picture.items.all, on: &output)
        last = picture
    }

    /// What's kept for the picture's items, as one drawing has it.
    public struct Held: ~Copyable {
        private var kept = Owned<Identity, O.Kept>()
        /// The picture being drawn, and the last one, when that was drawn all through.
        private var items: [Picture.Item] = []
        private var last: [Picture.Item]?
        /// Every item of the last picture, and those of this one drawn so far.
        private var (before, drawn): ([Identity: Picture.Item], [Identity: Picture.Item]) = ([:], [:])

        fileprivate init() {}

        fileprivate mutating func show(_ picture: Picture, after isAfterWhole: Bool) {
            (last, items) = (isAfterWhole ? items : nil, picture.items.all)
            (before, drawn) = (drawn, [:])
            guard !kept.isEmpty else { return }
            var seen: Set<Identity> = []
            picture.visit { seen.insert($0.identity) }
            kept.keep { seen.contains($0) }
        }

        /// Draws items in order, those behind first.
        public mutating func draw(_ items: Picture.Items, on output: inout O) throws(O.Failure) {
            try draw(items.all, on: &output)
        }

        /// Draws again all the picture has before an item, as it's drawn in order: every item before it, and of each
        /// that holds it, what it holds before it. For an item that's made from what's behind it, on an output that
        /// can't look at what it's drawn.
        public mutating func draw(before identity: Identity, on output: inout O) throws(O.Failure) {
            try draw(Picture.items(items, before: identity), on: &output)
        }

        /// Whether what's behind a thing, where it is, is what it was in the last picture: for a thing made from
        /// what's behind it, which is as it was only when that is too. Not known after a picture that wasn't drawn all
        /// through.
        public func isBehindSame(_ identity: Identity) -> Bool {
            guard let last else { return false }
            return Picture.behind(items, identity) == Picture.behind(last, identity)
        }

        /// The same, of only what's behind it where it is.
        public mutating func draw(behind identity: Identity, on output: inout O) throws(O.Failure) {
            try draw(Picture.behind(items, identity), on: &output)
        }

        /// What's kept for each is out of here while it's drawn, so one that holds others can have them drawn here too.
        fileprivate mutating func draw(_ items: [Picture.Item], on output: inout O) throws(O.Failure) {
            for item in items {
                var own = kept.remove(item.identity)
                let difference: Picture.Difference =
                    switch before[item.identity] {
                    case nil: .new
                    case item?: .same
                    case let was?: item.isOnlyMoved(from: was) ? .moved(from: was) : .changed(from: was)
                    }
                drawn[item.identity] = item
                do throws(O.Failure) {
                    switch item {
                    case .rectangle(let rectangle): try output.draw(rectangle, difference, with: &own)
                    case .text(let text): try output.draw(text, difference, with: &own)
                    case .path(let path): try output.draw(path, difference, with: &own)
                    case .masked(let masked): try output.draw(masked, difference, with: &own, on: &self)
                    case .filtered(let filtered): try output.draw(filtered, difference, with: &own, on: &self)
                    }
                } catch {
                    if let own { kept.insert(own, for: item.identity) }
                    throw error
                }
                if let own { kept.insert(own, for: item.identity) }
            }
        }
    }
}
