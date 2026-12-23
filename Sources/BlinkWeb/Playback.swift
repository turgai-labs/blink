public import Elementary

/// How a drawing, or an animation of a page's own, plays in the page.
public enum Playback: Hashable {
    /// By itself, starting again when it ends.
    case loop
    /// By itself, holding the last of it.
    case once
    /// With a section of the page: forwards as it's scrolled down, back as it's scrolled up. Moved by CSS, with no
    /// script; what CSS can't move in every browser stops the drawing with a message.
    case scrolling(ScrollSection)
}

/// A section of a page whose scrolling a scene follows: taller than the window, with what follows it held in place inside.
/// The scene starts as the section fills the window and ends as it's about to leave it.
public struct ScrollSection: Hashable, Sendable {
    public let name: String

    /// A section by a name of its own in the page: letters, digits and dashes, as CSS names a timeline.
    public init(_ name: String) {
        precondition(
            !name.isEmpty && name.unicodeScalars.allSatisfy { Self.isAllowed($0) },
            "a scroll section's name is letters, digits and dashes")
        self.name = name
    }

    /// The timeline its scrolling is in CSS, for a page's own styles to follow too.
    public var timeline: String { "--\(name)" }

    /// How what follows it is animated in CSS.
    var animation: String {
        "animation:linear both;animation-timeline:\(timeline);animation-range:contain 0% contain 100%"
    }

    private static func isAllowed(_ scalar: Unicode.Scalar) -> Bool {
        scalar == "-" || scalar.isASCII && (scalar.properties.isAlphabetic || ("0"..."9").contains(scalar))
    }
}

extension HTMLAttribute where Tag: HTMLTrait.Attributes.Global {
    /// Makes an element the section that scenes playing `.scrolling` follow.
    public static func follows(_ section: ScrollSection) -> Self {
        .style("view-timeline-name:\(section.timeline)")
    }
}
