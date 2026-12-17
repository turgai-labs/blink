import JavaScriptKit

/// The page's sound: a clock of its own, and nodes joined from sources to what's heard. A page may make no sound
/// before its viewer has done something in it: until then a context is `suspended`, and its clock stands still.
@JSClass(from: .global) struct AudioContext {
    @JSFunction init() throws(JSException)
    /// Seconds on its clock, which sounds are started against.
    @JSGetter var currentTime: Double
    /// `running` once the page may make sound, `suspended` before.
    @JSGetter var state: String
    @JSGetter var destination: AudioDestination
    /// Asks to run, which the page allows from within something the viewer did; answers with a promise.
    @JSFunction func resume() throws(JSException) -> JSObject
    /// Decodes a file's whole sound, answering with a promise of its buffer.
    @JSFunction func decodeAudioData(_ file: JSObject) throws(JSException) -> JSObject
    @JSFunction func createBufferSource() throws(JSException) -> AudioBufferSource
    @JSFunction func createGain() throws(JSException) -> AudioGain
}

/// What's heard.
@JSClass struct AudioDestination {}

/// A stretch of a decoded sound, played once.
@JSClass struct AudioBufferSource {
    @JSSetter func setBuffer(_ buffer: JSObject) throws(JSException)
    /// How fast it plays: faster is higher, as a tape.
    @JSGetter var playbackRate: AudioValue
    @JSFunction func connect(_ gain: AudioGain) throws(JSException)
    /// Plays from a time on the context's clock, from so far into the buffer, for so long of it.
    @JSFunction func start(_ when: Double, _ offset: Double, _ duration: Double) throws(JSException)
    @JSFunction func stop() throws(JSException)
}

/// How loud what passes through it is.
@JSClass struct AudioGain {
    @JSGetter var gain: AudioValue
    @JSFunction func connect(_ destination: AudioDestination) throws(JSException)
    @JSFunction func disconnect() throws(JSException)
}

/// A value of a node that can be set to change at times on the context's clock.
@JSClass struct AudioValue {
    @JSFunction func setValueAtTime(_ value: Double, _ time: Double) throws(JSException)
    @JSFunction func linearRampToValueAtTime(_ value: Double, _ time: Double) throws(JSException)
}

/// The page's own clock, in milliseconds since it opened, and its call before each time it draws.
@JSClass struct PagePerformance {
    @JSFunction func now() throws(JSException) -> Double
}

@JSGetter(jsName: "performance", from: .global) var pagePerformance: PagePerformance

@JSFunction(jsName: "requestAnimationFrame", from: .global)
func requestAnimationFrame(_ draw: JSTypedClosure<(Double) -> Void>) throws(JSException) -> Double

/// Takes back a call asked for with `requestAnimationFrame`, by the number that gave.
@JSFunction(jsName: "cancelAnimationFrame", from: .global)
func cancelAnimationFrame(_ request: Double) throws(JSException)
