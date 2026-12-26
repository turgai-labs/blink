import Blink
import Testing

/// A scene plays by one rule on every output: the moment for a time, with no clock of its own.
@Suite struct PlayheadTests {
    private static var scene: Scene { Scene(length: .seconds(4)) { Rectangle() } }

    @Test func pausedAtItsStartUntilPlayed() {
        let playhead = Playhead(Self.scene)
        #expect(!playhead.isPlaying)
        #expect(playhead.moment(at: 100) == .start)
    }

    @Test func aLoopComesRoundToItsStart() {
        var playhead = Playhead(Self.scene, playing: .loop)
        playhead.play(at: 10)
        #expect(playhead.moment(at: 11) == .seconds(1))
        #expect(playhead.moment(at: 15) == .seconds(1))
        #expect(playhead.rounds(at: 11) == 0)
        #expect(playhead.rounds(at: 15) == 1)
    }

    @Test func playedOnceItStaysOnItsLastFrame() {
        var playhead = Playhead(Self.scene, playing: .once)
        playhead.play(at: 10)
        #expect(playhead.moment(at: 12) == .seconds(2))
        #expect(playhead.moment(at: 99) == playhead.end)
        #expect(playhead.isLast(playhead.moment(at: 99)))
        #expect(!playhead.isLast(.seconds(2)))
    }

    @Test func pausedItHoldsWhereItWas() {
        var playhead = Playhead(Self.scene)
        playhead.play(at: 10)
        playhead.pause(at: 11.5)
        #expect(playhead.moment(at: 500) == .seconds(1.5))
        playhead.play(at: 600)
        #expect(playhead.moment(at: 601) == .seconds(2.5))
    }

    @Test func playedOnceAndOverItPlaysFromItsStart() {
        var playhead = Playhead(Self.scene, playing: .once)
        playhead.play(at: 0)
        playhead.pause(at: 50)
        #expect(playhead.resumesFrom == .start)
        playhead.play(at: 60)
        #expect(playhead.moment(at: 61) == .seconds(1))
    }

    @Test func playsOnFromAMomentItsGiven() {
        var playhead = Playhead(Self.scene)
        playhead.play(from: .seconds(3), at: 20)
        #expect(playhead.moment(at: 20.5) == .seconds(3.5))
        #expect(playhead.began == 17)
        playhead.pause(on: .seconds(1))
        #expect(playhead.began == nil)
        #expect(playhead.moment(at: 0) == .seconds(1))
    }
}
