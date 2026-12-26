/// What a scene needs that isn't in its drawing: the files its text, pictures and sound come from. A scene names them
/// by using them, so they're known from the scene as it's written, before it's laid out for any renderer: a renderer
/// can have them ready first.
public struct Resources: Hashable, Sendable {
    /// The typefaces of our own its text is in. The platform's own font isn't one: there's no file of it.
    public var typefaces: Set<Typeface> = []
    public var images: Set<ImageAsset> = []
    /// The videos it shows, or plays the sound of.
    public var videos: Set<VideoAsset> = []
    public var sounds: Set<AudioAsset> = []

    public init(
        typefaces: Set<Typeface> = [], images: Set<ImageAsset> = [], videos: Set<VideoAsset> = [],
        sounds: Set<AudioAsset> = []
    ) { (self.typefaces, self.images, self.videos, self.sounds) = (typefaces, images, videos, sounds) }

    public var isEmpty: Bool { typefaces.isEmpty && images.isEmpty && videos.isEmpty && sounds.isEmpty }
}

extension Scene {
    /// What the scene needs: every file anything in it is drawn or sounded from, each once.
    public var resources: Resources {
        var resources = Resources()
        for node in nodes { node.name(in: &resources) }
        return resources
    }
}

extension Node {
    /// Adds what the node and everything in it needs.
    fileprivate func name(in resources: inout Resources) {
        // A font is named where text is given one, and where what holds text gives it one for all of it.
        if case .typeface(let face) = font?.face { resources.typefaces.insert(face) }
        if let sound { resources.videos.insert(sound) }
        background?.name(in: &resources)
        for node in mask ?? [] { node.name(in: &resources) }
        switch content {
        case .line: break
        case .shape(let drawn): drawn.name(in: &resources)
        case .audio(let audio): resources.sounds.insert(audio.asset)
        case .camera(_, let nodes), .group(let nodes), .stack(_, _, let nodes), .run(_, let nodes),
            .part(_, let nodes), .frame(_, _, _, let nodes):
            for node in nodes { node.name(in: &resources) }
        }
    }
}

extension Drawn {
    fileprivate func name(in resources: inout Resources) {
        if case .text(let text) = size, case .typeface(let face) = text.font?.face { resources.typefaces.insert(face) }
        for coat in coats {
            guard case .picture(let picture) = coat.paint else { continue }
            switch picture.source {
            case .image(let asset): resources.images.insert(asset)
            case .video(let asset): resources.videos.insert(asset)
            }
        }
    }
}
