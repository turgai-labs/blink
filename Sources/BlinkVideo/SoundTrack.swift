#if canImport(AVFoundation)
    internal import AVFoundation
    internal import BlinkAVFoundation

    /// A scene's sound in a video file: its mix read as linear PCM, the clips played faster or slower with their pitch
    /// kept, and written as AAC by the same writer as the picture, which trims AAC's encoder delay itself. Stored before
    /// the picture rather than interleaved with it, so the writer takes all of it first, then the picture, and neither
    /// waits on the other.
    final class SoundTrack {
        private let reader: AVAssetReader
        private let provider: AVAssetReaderOutput.Provider<CMReadySampleBuffer<CMSampleBuffer.DynamicContent>>
        private let receiver: AVAssetWriterInput.SampleBufferReceiver

        /// The sound's input on a writer, added before the writer starts.
        init(mix: SoundMix, into writer: AVAssetWriter) throws {
            reader = try AVAssetReader(asset: mix.composition)
            let output = AVAssetReaderAudioMixOutput(
                audioTracks: mix.composition.tracks(withMediaType: .audio),
                audioSettings: [
                    AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
                    AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false, AVSampleRateKey: 48_000,
                    AVNumberOfChannelsKey: 2,
                ])
            output.audioMix = mix.audioMix
            output.audioTimePitchAlgorithm = SoundMix.pitch
            provider = reader.outputProvider(for: output)
            let input = AVAssetWriterInput(
                mediaType: .audio,
                outputSettings: [
                    AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 2,
                    AVEncoderBitRateKey: 192_000,
                ])
            input.mediaDataLocation = .beforeMainMediaDataNotInterleaved
            receiver = writer.inputReceiver(for: input)
        }

        /// Writes all of the sound, once the writer has started, and ends it.
        func write() async throws {
            guard reader.startReading() else {
                throw VideoRenderer.Failure.writer(
                    reader.error.map(String.init(describing:)) ?? "the sound couldn't be read")
            }
            while let buffer = try await provider.next() { try await receiver.append(buffer) }
            receiver.finish()
        }
    }
#endif
