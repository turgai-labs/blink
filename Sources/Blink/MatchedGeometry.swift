/// Where ids name one thing, as SwiftUI's `Namespace`: elements given the same id in the same one are matched. Two made
/// with the same name are the same.
public struct Namespace: Hashable {
    public let name: String

    public init(_ name: String) { self.name = name }
}

/// What's matched between elements: where they are, how big they are, or both, their frames.
public struct MatchedGeometryProperties: OptionSet, Hashable {
    public let rawValue: Int

    public init(rawValue: Int) { self.rawValue = rawValue }

    public static var position: Self { Self(rawValue: 1) }
    public static var size: Self { Self(rawValue: 2) }
    public static var frame: Self { [.position, .size] }
}

/// An element matched with others: what it's known by, and what it takes of theirs.
public struct MatchedGeometry: Hashable {
    /// An id in a namespace.
    public struct Key: Hashable {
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
    /// frame, as a box does, fills the other's; one as big as what's in it, as text is, is scaled to fit it.
    public func matchedGeometryEffect(
        id: String, in namespace: Namespace, properties: MatchedGeometryProperties = .frame
    ) -> some Element {
        eachNode {
            $0.changed {
                $0.matched = MatchedGeometry(
                    key: MatchedGeometry.Key(id: id, namespace: namespace), properties: properties)
            }
        }
    }
}
