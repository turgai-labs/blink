import Foundation
import Testing

@testable import Blink

/// A file that's cut short or changed is read as far as it can be, or isn't what it was said to be: never a crash.
struct DamagedFileTests {
    static let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()

    static func read(_ bytes: [UInt8]) {
        _ = try? VideoAsset(name: "clip", sources: [.init(bytes: bytes)])
        _ = VideoAsset.Samples(bytes)
        _ = try? ImageAsset(name: "picture", bytes: bytes)
    }

    /// The bytes that say what a file is: all of them but its pictures' own.
    static func header(_ bytes: [UInt8]) -> [Int] {
        Bytes.boxes(bytes, in: 0..<bytes.count).filter { $0.type != "mdat" }.flatMap { Array($0.content) }
    }

    @Test(arguments: [
        "Tests/Videos/h264.mp4", "Tests/Videos/hevc.mp4", "Tests/Videos/av1.mp4", "Examples/Assets/Steppe",
    ])
    func isReadOrRefused(path: String) throws {
        var url = Self.root.appending(path: path)
        if url.pathExtension.isEmpty {
            let files = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
            url = try #require(files.first { $0.pathExtension == "avif" })
        }
        let bytes = [UInt8](try Data(contentsOf: url))
        let header = Self.header(bytes)
        #expect(!header.isEmpty)
        for index in header {
            for value in [0, 1, 8, 0x7F, 0xFF] as [UInt8] {
                var changed = bytes
                changed[index] = value
                Self.read(changed)
            }
            Self.read(Array(bytes[..<index]))
        }
    }

    /// Each box of a file with nothing in it, and one said to be as long as can be.
    @Test func boxesOfAnyLength() {
        func box(_ type: String, _ content: [UInt8]) -> [UInt8] {
            let size = 8 + content.count
            return [24, 16, 8, 0].map { UInt8((size >> $0) & 0xFF) } + Array(type.utf8) + content
        }
        let longest = [0, 0, 0, 1] + Array("moov".utf8) + [0x7F] + [UInt8](repeating: 0xFF, count: 7)
        #expect(Bytes.boxes(box("free", []) + longest, in: 0..<24).count == 1)
        #expect(Bytes.boxes(box("meta", [0, 0]), in: 8..<10, after: 4).isEmpty)
        for inside in [box("pitm", []), box("pitm", [0]), []] {
            Self.read(box("ftyp", Array("avif".utf8)) + box("meta", [0, 0, 0, 0] + inside + box("iprp", [])))
        }
        Self.read(box("ftyp", Array("avif".utf8)) + box("meta", []))
    }
}
