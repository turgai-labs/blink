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

    /// Ends a picture, however drawing it went: what it only used to draw with, and the next may not, goes here.
    mutating func finish()

    // What's kept for an item is lent for as long as drawing it takes: none when the item has just come into the
    // picture, or keeps nothing. An item that holds others has the stage draw them.

    mutating func draw(_ box: Picture.Rectangle, with kept: inout Kept?) throws(Failure)
    mutating func draw(_ text: Picture.Text, with kept: inout Kept?) throws(Failure)
    mutating func draw(_ path: Picture.PaintedPath, with kept: inout Kept?) throws(Failure)
    mutating func draw(_ masked: Picture.Masked, with kept: inout Kept?, on stage: inout Stage<Self>.Held)
        throws(Failure)
    mutating func draw(_ filtered: Picture.Filtered, with kept: inout Kept?, on stage: inout Stage<Self>.Held)
        throws(Failure)
}

/// Where pictures are drawn, one after another, on one output. A thing is kept exactly as long as it's seen: what an
/// output keeps for an item is there while the item is in the picture, and dropped with the first picture it isn't
/// in, whatever was or wasn't drawn. Dropping the stage drops the output and all that's kept.
public struct Stage<O: Output & ~Copyable>: ~Copyable {
    /// Reached through a token for showing, and nowhere else.
    var output: O
    private var held = Held()

    public init(_ output: consuming O) { self.output = output }

    /// Draws a picture. Asked for through a token for showing: `withEffect(Showing(), by: &stage)`.
    mutating func draw(_ picture: Picture) throws(O.Failure) {
        try output.start(picture)
        defer { output.finish() }
        // What the picture no longer has goes once it's started, so an output that gathers its changes has these too.
        held.show(picture)
        try held.draw(picture.items.all, on: &output)
    }

    /// What's kept for the picture's items, as one drawing has it.
    public struct Held: ~Copyable {
        private var kept = Owned<Identity, O.Kept>()
        /// The picture being drawn.
        private var items: [Picture.Item] = []

        fileprivate init() {}

        fileprivate mutating func show(_ picture: Picture) {
            items = picture.items.all
            guard !kept.isEmpty else { return }
            var seen: Set<Identity> = []
            picture.visit { seen.insert($0.identity) }
            kept.keep { seen.contains($0) }
        }

        /// Draws items in order, those behind first.
        public mutating func draw(_ items: Picture.Items, on output: inout O) throws(O.Failure) {
            try draw(items.all, on: &output)
        }

        /// Draws again what the picture has before an item, as it's drawn in order: every item before it, and of each
        /// that holds it, what it holds before it. For an item that's made from what's behind it, on an output
        /// that can't look at what it's drawn. Only what reaches into an area, when one is given.
        public mutating func draw(before identity: Identity, reaching area: Rect? = nil, on output: inout O)
            throws(O.Failure)
        {
            var before = Picture.items(items, before: identity)
            if let area {
                before = before.filter { Picture.reach(of: [$0]).map { $0.meets(area) } ?? false }
            }
            try draw(before, on: &output)
        }

        /// What's kept for each is out of here while it's drawn, so one that holds others can have them drawn here too.
        fileprivate mutating func draw(_ items: [Picture.Item], on output: inout O) throws(O.Failure) {
            for item in items {
                var own = kept.remove(item.identity)
                do throws(O.Failure) {
                    switch item {
                    case .rectangle(let rectangle): try output.draw(rectangle, with: &own)
                    case .text(let text): try output.draw(text, with: &own)
                    case .path(let path): try output.draw(path, with: &own)
                    case .masked(let masked): try output.draw(masked, with: &own, on: &self)
                    case .filtered(let filtered): try output.draw(filtered, with: &own, on: &self)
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
