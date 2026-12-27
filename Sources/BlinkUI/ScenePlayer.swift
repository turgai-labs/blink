#if canImport(SwiftUI)
    public import BlinkLayout
    internal import BlinkCoreText
    public import SwiftUI

    /// A scene to watch while it's written, as AVKit's `VideoPlayer` is a video to watch: playing in a loop or paused,
    /// with a scrubber, the moment and the frame. Made for previews: `#Preview { ScenePlayer(scene) }`.
    public struct ScenePlayer: View {
        private let composition: Composition
        /// Where it is, as every output plays a scene: playing in a loop from the moment the view is made.
        @State private var playhead: Playhead
        @State private var sound: SoundPlayer?

        /// Plays a composition made once.
        public init(_ composition: Composition) {
            self.composition = composition
            var playhead = Playhead(composition.scene, playing: .loop)
            playhead.play(at: Self.time(.now))
            _playhead = State(initialValue: playhead)
        }

        /// A date as seconds on the clock on the wall, which the playhead is given.
        private static func time(_ date: Date) -> Double { date.timeIntervalSinceReferenceDate }
        /// Plays a scene, laid out with Core Text each time the view is made.
        public init(_ scene: Blink.Scene) { self.init(Composition(scene, measure: .coreText)) }

        private var scene: Blink.Scene { composition.scene }

        public var body: some View {
            TimelineView(.animation(paused: isPaused)) { timeline in
                let moment = moment(at: timeline.date)
                VStack(spacing: 12) {
                    PictureView(fitting: composition.picture(at: moment)).equatable()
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
                                set: { playhead.pause(on: .seconds($0)) }),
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
            .onChange(of: playhead) { followPlayback() }
            .onChange(of: sound == nil) { followPlayback() }
        }

        /// The sound playing from where the scene is, or paused with it.
        private func followPlayback() {
            if playhead.isPlaying { sound?.play(from: moment(at: .now)) } else { sound?.pause() }
        }

        /// How many times it's played round, while it plays.
        private func loop(at date: Date) -> Int { playhead.rounds(at: Self.time(date)) }

        private var isPaused: Bool { !playhead.isPlaying }

        /// The moment showing at a date: where it's paused, or how long it's played, looping.
        private func moment(at date: Date) -> Moment { playhead.moment(at: Self.time(date)) }

        /// Pauses where it is, or plays on from where it's paused.
        private func toggle(at moment: Moment) {
            if playhead.isPlaying { playhead.pause(on: moment) } else { playhead.play(at: Self.time(.now)) }
        }
    }
#endif
