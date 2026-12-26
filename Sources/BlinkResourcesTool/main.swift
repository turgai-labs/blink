import Blink
import Foundation

/// Writes the Swift that names a target's resource files: run by the `BlinkResources` plugin as the target is built,
/// with where to write and then each file. Every file is read here with Blink's own code, so what's written holds
/// what was found in it, and a file Blink would refuse stops the build.

/// What stops the build: the file it's about first, as the build shows it against that file.
struct Refused: Error {
    let file: URL
    let why: String
}

/// A name a scene uses for a file: its own, without what kind it is, its first letter small and each `-` or `_` gone
/// with the next letter made big.
func member(for name: String) -> String {
    let words = name.split(whereSeparator: { $0 == "-" || $0 == "_" }).map(String.init)
    let joined = words.enumerated().map { index, word in
        (index == 0 ? word.prefix(1).lowercased() : word.prefix(1).uppercased()) + word.dropFirst()
    }.joined()
    return joined.first.map { $0.isNumber } == true ? "_" + joined : joined
}

func literal(_ bytes: [UInt8]) -> String { "[" + bytes.map { String($0) }.joined(separator: ",") + "]" }

func literal(_ length: Length) -> String {
    let (seconds, attoseconds) = length.duration.components
    return "Duration(secondsComponent: \(seconds), attosecondsComponent: \(attoseconds))"
}

/// One file as a named value: which type it's a member of, and the value.
func value(of file: URL) throws -> (type: String, name: String, value: String) {
    let name = file.deletingPathExtension().lastPathComponent
    let bytes: [UInt8]
    do { bytes = [UInt8](try Data(contentsOf: file)) } catch {
        throw Refused(file: file, why: "can't be read: \(error)")
    }
    let store = "bytes: \(literal(bytes))"
    do {
        switch file.pathExtension.lowercased() {
        case "ttf", "otf":
            let face = try Typeface(name: name, bytes: bytes)
            guard case .file(let format, _) = face.source else { preconditionFailure("made from its bytes") }
            return ("Typeface", name, "Typeface(checked: \"\(face.name)\", .\(format), \(store))")
        case "png", "jpg", "jpeg", "webp", "avif":
            let image = try ImageAsset(name: name, bytes: bytes)
            return (
                "ImageAsset", name,
                "ImageAsset(checked: \"\(image.name)\", .\(image.format), pixels: (\(image.pixels.width), \(image.pixels.height)), \(store))"
            )
        case "mp4", "mov":
            let video = try VideoAsset(name: name, bytes: bytes)
            return (
                "VideoAsset", name,
                "VideoAsset(checked: \"\(video.name)\", .\(video.container), pixels: (\(video.pixels.width), \(video.pixels.height)), length: \(literal(video.length)), hasSound: \(video.hasSound), \(store))"
            )
        case "m4a", "wav":
            let sound = try AudioAsset(name: name, bytes: bytes)
            return (
                "AudioAsset", name,
                "AudioAsset(checked: \"\(sound.name)\", .\(sound.format), length: \(literal(sound.length)), \(store))"
            )
        default:
            throw Refused(
                file: file,
                why: "isn't a kind of file a scene uses: a font (ttf, otf), a picture (png, jpg, webp, avif), "
                    + "a video (mp4, mov) or a sound (m4a, wav)")
        }
    } catch let failure as AssetFailure {
        throw Refused(file: file, why: "\(failure)")
    }
}

func write(_ files: [URL], to written: URL) throws {
    var members: [String: [(name: String, value: String, file: URL)]] = [:]
    for file in files {
        let made = try value(of: file)
        let name = member(for: made.name)
        if let other = members[made.type]?.first(where: { $0.name == name }) {
            throw Refused(file: file, why: "would have the name of \(other.file.lastPathComponent): .\(name)")
        }
        members[made.type, default: []].append((name, made.value, file))
    }
    var source = "// Written by BlinkResources as this target is built, from its Resources folder.\n"
    // No access level said: a target whose other files say none would be refused one said here.
    source += "@_spi(Resources) import Blink\n"
    for (type, values) in members.sorted(by: { $0.key < $1.key }) {
        source += "\nextension \(type) {\n"
        for value in values {
            source += "    /// \(value.file.lastPathComponent), as it was when this was built.\n"
            source += "    nonisolated static let `\(value.name)` = \(value.value)\n"
        }
        source += "}\n"
    }
    try source.write(to: written, atomically: true, encoding: .utf8)
}

let arguments = CommandLine.arguments
guard arguments.count >= 2 else {
    FileHandle.standardError.write(Data("BlinkResourcesTool <the Swift file to write> <each resource file>\n".utf8))
    exit(2)
}
do {
    try write(arguments.dropFirst(2).map { URL(filePath: $0) }, to: URL(filePath: arguments[1]))
} catch let refused as Refused {
    // As a compiler says it, so the build shows it against the file.
    FileHandle.standardError.write(Data("\(refused.file.path): error: \(refused.why)\n".utf8))
    exit(1)
}
