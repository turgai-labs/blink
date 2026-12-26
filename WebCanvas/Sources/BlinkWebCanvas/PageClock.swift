import BlinkLayout
import JavaScriptKit

/// A page's frames and its clock: outside. Asked for through a token, in a scope around a page's frames.
struct Framing: Outside {
    typealias Performer = PageFrames
}

/// A page's call before each time it draws, to whoever asked to hear it, and the page's clock. It owns the call it's
/// asked the page for and the function the page calls: dropped, the call is taken back and the function let go.
struct PageFrames: ~Copyable {
    private var heard: JSTypedClosure<(Double) -> Void>?
    /// The page's number for the call it's been asked to make: none when none is asked for.
    private var request: Double?

    init() {}

    deinit {
        let (heard, request) = (heard, request)
        logged { () throws(JSException) in
            if let request { try cancelAnimationFrame(request) }
        }
        heard?.release()
    }

    fileprivate mutating func hear(_ frame: @escaping () -> Void) {
        heard?.release()
        heard = JSTypedClosure<(Double) -> Void> { _ in frame() }
    }

    fileprivate mutating func ask() throws(JSException) {
        guard request == nil, let heard else { return }
        request = try requestAnimationFrame(heard)
    }

    fileprivate mutating func came() { request = nil }

    fileprivate mutating func cancel() throws(JSException) {
        if let request { try cancelAnimationFrame(request) }
        request = nil
    }

    fileprivate var now: Double {
        get throws(JSException) { try pagePerformance.now() / 1000 }
    }
}

extension Token where Effect == Framing {
    /// Has the page's frames heard: each one asked for calls this, before the page draws.
    mutating func hear(_ frame: @escaping () -> Void) { performer.hear(frame) }

    /// Asks the page for its next frame, unless one is asked for already.
    mutating func ask() throws(JSException) { try performer.ask() }

    /// The frame asked for has come: the next has to be asked for again.
    mutating func came() { performer.came() }

    /// Takes back the frame asked for.
    mutating func cancel() throws(JSException) { try performer.cancel() }

    /// Seconds on the page's clock, since it opened.
    var now: Double {
        get throws(JSException) { try performer.now }
    }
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
