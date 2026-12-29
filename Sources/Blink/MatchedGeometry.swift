/// Where ids name one thing, as SwiftUI's `Namespace`: elements given the same id in the same one are matched. Two made
/// with the same name are the same.
public struct Namespace: Hashable, Sendable {
    public let name: String

    public init(_ name: String) { self.name = name }
}

/// What's matched between elements: where they are and how big, their frames; their outlines, corners and all; and,
/// when asked for, their colours.
public struct MatchedGeometryProperties: OptionSet, Hashable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) { self.rawValue = rawValue }

    public static var position: Self { Self(rawValue: 1) }
    public static var size: Self { Self(rawValue: 2) }
    public static var frame: Self { [.position, .size] }
    /// The outline: a box's corners, a circle, any shape's.
    public static var shape: Self { Self(rawValue: 4) }
    /// The colour it's filled, stroked or written in; a gradient has none to match.
    public static var color: Self { Self(rawValue: 8) }
    /// The frame and the outline: what's matched unless said.
    public static var geometry: Self { [.frame, .shape] }
}

/// An element matched with others: what it's known by, and what it takes of theirs.
public struct MatchedGeometry: Hashable, Sendable {
    /// An id in a namespace.
    public struct Key: Hashable, Sendable {
        public let id: String
        public let namespace: Namespace
    }

    public let key: Key
    public let properties: MatchedGeometryProperties
}

extension Element {
    /// Matches the element with others of its id, as SwiftUI's `matchedGeometryEffect`. When the run it's in starts and
    /// is animated, it starts in the frame of the one that was showing and ends in its own; when its run is cut as
    /// another's starts, it goes to that one's frame while its transition takes it out. An element that fills its
    /// frame, as a box or any shape does, fills the other's, its outline becoming its own on the way; one as big as
    /// what's in it, as text is, is scaled to fit it.
    public func matchedGeometryEffect(
        id: String, in namespace: Namespace, properties: MatchedGeometryProperties = .geometry
    ) -> some Element {
        let matched = MatchedGeometry(key: MatchedGeometry.Key(id: id, namespace: namespace), properties: properties)
        return eachNode { $0.matching(matched) }
    }
}

extension Node {
    /// The node matched with others. A frame given to a shape alone is the shape's own, so the shape is what's matched
    /// and fills whatever frame it's in on the way.
    fileprivate func matching(_ matched: MatchedGeometry) -> Node {
        if case .frame(let width?, let height?, let alignment, let nodes) = content, nodes.count == 1,
            case .shape = nodes[0].content, nodes[0].given.isEmpty, padding == .zero, background == nil, mask == nil
        {
            let shape = nodes[0].changed { $0.matched = matched }
            return replacing(.frame(width: width, height: height, alignment: alignment, [shape]))
        }
        return changed { $0.matched = matched }
    }
}
