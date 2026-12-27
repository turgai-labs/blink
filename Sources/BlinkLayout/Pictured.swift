public import Blink

/// What a picture holds. Anything in one can be asked these, with nothing drawn: it's how what's in a picture is known
/// before a renderer has it.
public protocol Pictured {
    var identity: Identity { get }
    /// A rectangle nothing it draws is outside of; none when it draws nothing.
    var reach: Rect? { get }
    /// Whether it's made from what's drawn behind it, and not only from what it holds.
    var readsBehind: Bool { get }
}

extension Picture.Rectangle: Pictured {
    public var reach: Rect? { Picture.reach(of: [.rectangle(self)]) }
    public var readsBehind: Bool { false }
}

extension Picture.Text: Pictured {
    public var reach: Rect? { Picture.reach(of: [.text(self)]) }
    public var readsBehind: Bool { false }
}

extension Picture.PaintedPath: Pictured {
    public var reach: Rect? { Picture.reach(of: [.path(self)]) }
    public var readsBehind: Bool { false }
}

extension Picture.Masked: Pictured {
    public var reach: Rect? { Picture.reach(of: [.masked(self)]) }
    public var readsBehind: Bool { false }
}

extension Picture.Filtered: Pictured {
    public var reach: Rect? { Picture.reach(of: [.filtered(self)]) }
    public var readsBehind: Bool { filter.readsBehind }
}

extension Picture.Item: Pictured {
    public var reach: Rect? { Picture.reach(of: [self]) }
}
