#if canImport(CoreText)
    public import Blink
    internal import Foundation
    internal import Synchronization

    /// The files Apple's frameworks draw from, as bytes: an asset's own, or read from its URL, a file on disk or one
    /// fetched, once for the whole process however many frames draw it. Shared state behind a mutex, as `Typefaces`.
    public enum Files {
        private static let read = Mutex<[URL: [UInt8]]>([:])

        /// A file's bytes. Reading from a URL waits for it: at once for a file on disk, as long as the network takes
        /// for one that's fetched. A URL with nothing to read at it throws what Foundation says.
        public static func bytes(of source: FileSource) throws -> [UInt8] {
            switch source {
            case .file(let bytes): return bytes
            case .url(let url): return try bytes(at: url)
            }
        }

        static func bytes(at url: URL) throws -> [UInt8] {
            if let bytes = read.withLock({ $0[url] }) { return bytes }
            let bytes = [UInt8](try Data(contentsOf: url))
            read.withLock { $0[url] = bytes }
            return bytes
        }
    }
#endif

#if canImport(ImageIO)
    public import CoreGraphics
    internal import ImageIO
    internal import OSLog

    /// A picture file as Core Graphics draws it, which the video and SwiftUI outputs both do.
    public enum Pictures {
        /// The picture decoded from its file or the file at its URL; none when that can't be read or isn't a picture
        /// ImageIO decodes, which is logged.
        public static func decoded(_ asset: ImageAsset) -> CGImage? {
            let log = Logger(subsystem: "Blink", category: "pictures")
            do {
                let bytes = try Files.bytes(of: asset.source)
                guard let source = CGImageSourceCreateWithData(Data(bytes) as CFData, nil),
                    let picture = CGImageSourceCreateImageAtIndex(source, 0, nil)
                else {
                    log.error("\(asset.name) isn't a picture ImageIO decodes")
                    return nil
                }
                return picture
            } catch {
                log.error("\(asset.name) couldn't be read: \(error)")
                return nil
            }
        }
    }
#endif
