/// Motion, written once: elements whose properties change over time, at a size and a frame rate, for a length of time.
/// Layout places its elements once; renderers draw them, each with its own engine.
public struct Scene {
    public let size: Size
    public let rate: FrameRate
    public let length: Length
    public let background: Color
    public let nodes: [Node]
    /// Every frame, first to last. A scene always has at least one, so a zero-length scene is a still.
    public let frames: [Frame]
    /// How it comes in, in a group of scenes; none when it simply cuts in.
    var transition: Transitioning?

    public init(
        size: Size = .hd1080, rate: FrameRate = .fps60, length: Length, background: Color = .black,
        @ElementBuilder _ elements: () -> Elements
    ) {
        self.init(size: size, rate: rate, length: length, background: background, nodes: elements().nodes)
    }

    init(size: Size, rate: FrameRate, length: Length, background: Color, nodes: [Node]) {
        (self.size, self.rate, self.length, self.background, self.nodes) = (size, rate, length, background, nodes)
        let count = max(1, Int((length.seconds * Double(rate.perSecond)).rounded()))
        frames = (0..<count).map { Frame(index: $0) }
    }

    /// The frame showing at a moment; before the start the first, past the end the last.
    public func frame(at moment: Moment) -> Frame {
        frames[min(frames.count - 1, max(0, rate.index(at: moment)))]
    }
}

/// What an output does when a scene it plays ends. The scene says how things move, and whoever shows it when.
public enum Playing: Hashable, Sendable {
    /// Starts again.
    case loop
    /// Stops, holding the last of it.
    case once
}

/// Which element an element is: the path to it through the scene, each step its kind and place among its siblings, or
/// the name it was given.
public struct Identity: Hashable, CustomStringConvertible, Sendable {
    public enum Step: Hashable, CustomStringConvertible, Sendable {
        case placed(kind: String, place: Int)
        /// A part, by its type and its place, as SwiftUI's structural identity is: the same type at the same place is
        /// the same part. Its type is known by its identifier, which needs no reflection.
        case part(ObjectIdentifier, place: Int)
        case named(String)
        /// What's drawn behind an element.
        case background
        /// What an element is, inside its padding and in front of its background.
        case content
        /// What an element shows through.
        case mask
        /// An element's picture after one of its filters, by the filter's place among them.
        case filter(Int)

        public var description: String {
            switch self {
            case .placed(let kind, let place): "\(kind)-\(place)"
            case .part(_, let place): "part-\(place)"
            case .named(let name): name
            case .background: "background"
            case .content: "content"
            case .mask: "mask"
            case .filter(let place): "filter-\(place)"
            }
        }
    }

    public let steps: [Step]

    public static var scene: Self { Identity(steps: []) }

    public func appending(_ step: Step) -> Identity { Identity(steps: steps + [step]) }
    public var description: String { steps.map({ $0.description }).joined(separator: " › ") }
}
