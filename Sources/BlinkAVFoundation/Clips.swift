#if canImport(AVFoundation)
    internal import Blink
    internal import CryptoKit
    internal import Foundation

    /// Each video's and sound's file: AVFoundation reads files, not bytes. Named by what's in it, so a clip has one file however
    /// many times it's used or run, and nothing piles up, on disk or in memory.
    enum Clips {
        /// Where AVFoundation reads a video from: its own URL, a file on disk or one it streams, or the file its
        /// bytes are in, written the first time any run asks for it, then found again by what's in it.
        static func url(of asset: VideoAsset) throws -> URL {
            let kind =
                switch asset.container {
                case .mp4: "mp4"
                case .quickTime: "mov"
                }
            return try url(of: asset.source, kind: kind)
        }

        /// Where AVFoundation reads a sound from, as it reads a video.
        static func url(of asset: AudioAsset) throws -> URL {
            let kind =
                switch asset.format {
                case .m4a: "m4a"
                case .wav: "wav"
                case .mp3: "mp3"
                }
            return try url(of: asset.source, kind: kind)
        }

        private static func url(of source: FileSource, kind: String) throws -> URL {
            let bytes: [UInt8]
            switch source {
            case .url(let url): return url
            case .file(let file): bytes = file
            }
            let folder = FileManager.default.temporaryDirectory.appending(path: "blink-videos")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
            let url = folder.appending(path: "\(digest).\(kind)")
            // Written whole or not at all, so two asking at once leave the same file.
            if !FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) {
                try Data(bytes).write(to: url, options: .atomic)
            }
            return url
        }
    }
#endif
