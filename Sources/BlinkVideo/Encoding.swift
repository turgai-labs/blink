#if canImport(AVFoundation)
    internal import AVFoundation
    internal import Blink
    internal import CoreVideo
    internal import VideoToolbox

    /// How a format is told to AVFoundation and CoreVideo: pure, from the format and the frame's size and rate.
    enum Encoding {
        static func pixelFormat(_ depth: VideoRenderer.Format.Depth) -> OSType {
            switch depth {
            case .sRGB8: kCVPixelFormatType_32BGRA
            case .displayP3TenBit: kCVPixelFormatType_ARGB2101010LEPacked
            }
        }

        static func fileType(_ codec: VideoRenderer.Format.Codec) -> AVFileType {
            switch codec {
            case .hevc: .mp4
            case .proRes422, .proRes4444: .mov
            }
        }

        static func settings(_ format: VideoRenderer.Format, width: Int, height: Int, framesPerSecond: Double)
            -> [String:
            Any]
        {
            let primaries =
                switch format.depth {
                case .sRGB8: AVVideoColorPrimaries_ITU_R_709_2
                case .displayP3TenBit: AVVideoColorPrimaries_P3_D65
                }
            let common: [String: Any] = [
                AVVideoWidthKey: width, AVVideoHeightKey: height,
                AVVideoColorPropertiesKey: [
                    AVVideoColorPrimariesKey: primaries,
                    AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                    AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
                ],
            ]
            switch format.codec {
            case .hevc:
                let profile: [String: Any] =
                    switch format.depth {
                    case .sRGB8: [:]
                    case .displayP3TenBit: [AVVideoProfileLevelKey: kVTProfileLevel_HEVC_Main10_AutoLevel as String]
                    }
                let compression: [String: Any] = [
                    // About a fifth of a bit a pixel: crisp edges on flat colour without a large file.
                    AVVideoAverageBitRateKey: Int(Double(width * height) * framesPerSecond * 0.2),
                    AVVideoExpectedSourceFrameRateKey: framesPerSecond,
                ].merging(profile) { $1 }
                return common.merging([
                    AVVideoCodecKey: AVVideoCodecType.hevc, AVVideoCompressionPropertiesKey: compression,
                ]) { $1 }
            #if !os(visionOS)
                case .proRes422: return common.merging([AVVideoCodecKey: AVVideoCodecType.proRes422]) { $1 }
                case .proRes4444: return common.merging([AVVideoCodecKey: AVVideoCodecType.proRes4444]) { $1 }
            #endif
            }
        }
    }
#endif
