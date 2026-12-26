import Blink
import BlinkLayout
import Foundation
import Testing

/// A scene names what it needs by using it: the files are known from the scene as written, before any layout.
struct ResourcesTests {
    private static let address = URL(string: "https://example.com/file")!
    private static var geist: Typeface { get throws { try Typeface(name: "Geist", url: address) } }
    private static var hero: ImageAsset {
        get throws { try ImageAsset(name: "hero", url: address, format: .png, pixels: (40, 20)) }
    }
    private static var sky: VideoAsset {
        get throws {
            try VideoAsset(
                name: "sky", url: address, container: .mp4, pixels: (400, 200), length: .seconds(2), hasSound: true)
        }
    }
    private static var tune: AudioAsset {
        get throws { try AudioAsset(name: "tune", url: address, format: .mp3, length: .seconds(3)) }
    }

    @Test func aSceneOfShapesNeedsNothing() {
        let scene = Scene(size: Size(width: 100, height: 100), length: .seconds(1)) {
            Circle().fill(.white)
            Text("in the platform's own font")
        }
        #expect(scene.resources.isEmpty)
    }

    @Test func everyFileUsedIsNamedOnce() throws {
        let (geist, hero, sky, tune) = (try Self.geist, try Self.hero, try Self.sky, try Self.tune)
        let scene = Scene(size: Size(width: 400, height: 400), length: .seconds(4)) {
            Text("look").font(.custom(geist, size: 40))
            Text("again").font(.custom(geist, size: 20))
            Image(hero)
            Video(sky)
            Audio(tune)
        }
        #expect(
            scene.resources == Resources(typefaces: [geist], images: [hero], videos: [sky], sounds: [tune]))
    }

    @Test func whereverItsUsed() throws {
        let (geist, hero, sky) = (try Self.geist, try Self.hero, try Self.sky)
        let scene = Scene(size: Size(width: 400, height: 400), length: .seconds(4)) {
            // A font given to all the text in something, a picture behind something, a video something shows through,
            // and all of it only for a stretch of the scene.
            Run(from: .start + .seconds(2)) {
                Stack(.vertical) { Text("look") }.font(.custom(geist, size: 40))
                Circle().fill(.white).background(Image(hero)).mask { Video(sky) }
            }
        }
        #expect(scene.resources == Resources(typefaces: [geist], images: [hero], videos: [sky]))
    }

    @Test func layoutFindsTheSame() throws {
        let (geist, hero, sky) = (try Self.geist, try Self.hero, try Self.sky)
        let scene = Scene(size: Size(width: 400, height: 400), length: .seconds(4)) {
            Text("look").font(.custom(geist, size: 40))
            Image(hero)
            Video(sky)
        }
        let composition = Composition(scene, measure: CompositionTests.measure)
        #expect(scene.resources.typefaces == composition.typefaces)
        #expect(scene.resources.images == composition.images)
        #expect(scene.resources.videos == composition.videos)
    }
}
