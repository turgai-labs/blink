#if canImport(AVFoundation)
    @_exported public import Blink
    public import Foundation
    internal import CoreGraphics

    /// What a video is made as: how it's encoded, at what quality, and what can go wrong.
    extension VideoRenderer {
        /// How a video is encoded.
        public struct Format: Hashable {
            public enum Codec: Hashable {
                case hevc
                /// ProRes, for editing; not on visionOS, which can't encode it.
                @available(visionOS, unavailable) case proRes422
                @available(visionOS, unavailable) case proRes4444
            }

            public enum Depth: Hashable {
                /// 8 bits a channel, sRGB: plays the same everywhere.
                case sRGB8
                /// 10 bits a channel, Display P3: more vivid colour and smoother gradients where the screen shows it.
                case displayP3TenBit
            }

            public let codec: Codec
            public let depth: Depth

            public init(_ codec: Codec, _ depth: Depth) { (self.codec, self.depth) = (codec, depth) }

            public static var hevc: Self { Format(.hevc, .sRGB8) }
            public static var hevcP3: Self { Format(.hevc, .displayP3TenBit) }
            @available(visionOS, unavailable) public static var proRes: Self { Format(.proRes422, .displayP3TenBit) }

            /// The file a video in this format is written as.
            public var fileExtension: String { codec == .hevc ? "mp4" : "mov" }
        }

        /// A quicker, rougher render to check motion: smaller, and skipping frames.
        public struct Draft: Hashable {
            public let scale: Double
            public let everyNthFrame: Int

            /// A draft, if it draws something and steps forward.
            public init?(scale: Double, everyNthFrame: Int) {
                guard scale > 0, scale <= 1, everyNthFrame > 0 else { return nil }
                (self.scale, self.everyNthFrame) = (scale, everyNthFrame)
            }
            private init(always scale: Double, _ everyNthFrame: Int) {
                (self.scale, self.everyNthFrame) = (scale, everyNthFrame)
            }

            public static var full: Self { Draft(always: 1, 1) }
            public static var quick: Self { Draft(always: 0.5, 2) }
        }

        /// What went wrong making a video or a picture.
        public enum Failure: Error, Sendable, CustomStringConvertible {
            case noGPU
            case noTexture
            case writer(String)
            case image

            public var description: String {
                switch self {
                case .noGPU: "no GPU to draw with"
                case .noTexture: "the GPU couldn't make a texture to draw into"
                case .writer(let reason): "the video couldn't be written: \(reason)"
                case .image: "the frame couldn't be made a picture"
                }
            }
        }

        /// Where each cell of a grid of pictures goes: pure layout, drawn by the renderer.
        struct Grid {
            let columns: Int
            let rows: Int
            let cell: CGSize

            init(cells: Int, columns: Int, width: Int, aspect: Size) {
                self.columns = max(1, columns)
                rows = (max(1, cells) + self.columns - 1) / self.columns
                let cellWidth = Double(width) / Double(self.columns)
                cell = CGSize(width: cellWidth, height: cellWidth * aspect.height.points / max(1, aspect.width.points))
            }

            var size: CGSize { CGSize(width: cell.width * Double(columns), height: cell.height * Double(rows)) }

            /// The rect of a cell, counting rows from the top in a context whose origin is at the bottom.
            func rect(of index: Int) -> CGRect {
                CGRect(
                    x: Double(index % columns) * cell.width, y: size.height - Double(index / columns + 1) * cell.height,
                    width: cell.width, height: cell.height)
            }
        }
    }
#endif
