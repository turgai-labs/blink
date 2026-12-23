#if canImport(SwiftUI)
    public import BlinkLayout
    internal import BlinkCoreText
    public import SwiftUI

    /// A scene to watch while it's written, as AVKit's `VideoPlayer` is a video to watch: playing in a loop or paused,
    /// with a scrubber, the moment and the frame. Made for previews: `#Preview { ScenePlayer(scene) }`.
    public struct ScenePlayer: View {
        /// Whether it plays, and from when; or where it's paused.
        private enum Playback: Equatable {
            /// Playing, at its start at this date, and looping.
            case playing(since: Date)
            case paused(at: Moment)
        }

        private let composition: Composition
        @State private var playback: Playback = .playing(since: .now)
        @State private var frames = DecodedFrames()
        @State private var glass = GlassMaps()
        @State private var sound: SoundPlayer?

        /// Plays a composition made once.
        public init(_ composition: Composition) { self.composition = composition }
        /// Plays a scene, laid out with Core Text each time the view is made.
        public init(_ scene: Blink.Scene) { self.init(Composition(scene, measure: .coreText)) }

        private var scene: Blink.Scene { composition.scene }

        public var body: some View {
            TimelineView(.animation(paused: isPaused)) { timeline in
                let moment = moment(at: timeline.date)
                VStack(spacing: 12) {
                    Canvas { context, size in
                        composition.picture(at: moment).draw(
                            in: &context, fitting: size, frames: frames.frame(for:), glass: glass)
                    }
                    .aspectRatio(
                        CGSize(width: scene.size.width.points, height: scene.size.height.points), contentMode: .fit)
                    HStack(spacing: 12) {
                        Button(isPaused ? "Play" : "Pause", systemImage: isPaused ? "play.fill" : "pause.fill") {
                            toggle(at: moment)
                        }
                        .labelStyle(.iconOnly)
                        Slider(
                            value: Binding(
                                get: { moment.seconds },
                                set: { playback = .paused(at: .seconds($0)) }),
                            in: 0...max(scene.length.seconds, 0.001))
                        Text(
                            "\(moment.seconds.formatted(.number.precision(.fractionLength(2)))) s · frame \(scene.frame(at: moment).index)"
                        )
                        .font(.caption.monospacedDigit())
                        // The scrubber gives way, not the time.
                        .fixedSize()
                    }
                }
                // Each time round the loop, the sound starts again from the start.
                .onChange(of: loop(at: timeline.date)) { if !isPaused { sound?.play(from: .start) } }
            }
            .task { sound = await SoundPlayer.of(composition) }
            .onChange(of: playback) { followPlayback() }
            .onChange(of: sound == nil) { followPlayback() }
        }

        /// The sound playing from where the scene is, or paused with it.
        private func followPlayback() {
            switch playback {
            case .playing: sound?.play(from: moment(at: .now))
            case .paused: sound?.pause()
            }
        }

        /// How many times it's played round, while it plays.
        private func loop(at date: Date) -> Int {
            guard case .playing(let since) = playback else { return 0 }
            let length = max(scene.length.seconds, 1 / Double(scene.rate.perSecond))
            return Int(date.timeIntervalSince(since) / length)
        }

        private var isPaused: Bool {
            if case .paused = playback { true } else { false }
        }

        /// The moment showing at a date: where it's paused, or how long it's played, looping.
        private func moment(at date: Date) -> Moment {
            switch playback {
            case .paused(let moment): return moment
            case .playing(let since):
                let loop = max(scene.length.seconds, 1 / Double(scene.rate.perSecond))
                return .seconds(date.timeIntervalSince(since).truncatingRemainder(dividingBy: loop))
            }
        }

        /// Pauses where it is, or plays on from where it's paused.
        private func toggle(at moment: Moment) {
            switch playback {
            case .playing: playback = .paused(at: moment)
            case .paused(let moment): playback = .playing(since: .now.addingTimeInterval(-moment.seconds))
            }
        }
    }
#endif
