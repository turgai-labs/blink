import JavaScriptKit

/// Where a page's players live: the page's own thread, as a global actor, which is what `@MainActor` is where the main
/// actor runs. What's marked with it is one domain: its parts call each other at once, anything else waits a turn of
/// the page to step in, and the compiler checks both. The day main-actor work runs in a page's build, this goes and
/// its name is replaced by `@MainActor`.
@globalActor public actor PageActor {
    public static let shared = PageActor()
    public nonisolated var unownedExecutor: UnownedSerialExecutor { PageExecutor.shared.asUnownedSerialExecutor() }
}

/// A page's own thread as an executor, as Swift has them. A job given to it runs in the page's very next turn, before
/// the page does anything else. It keeps nothing itself, as the page keeps what waits.
final class PageExecutor: SerialExecutor {
    static let shared = PageExecutor()

    func enqueue(_ job: consuming ExecutorJob) {
        let job = UnownedJob(job)
        _ = JSObject.global.queueMicrotask!(
            JSOneshotClosure { [self] _ in
                job.runSynchronously(on: asUnownedSerialExecutor())
                return .undefined
            })
    }

    func asUnownedSerialExecutor() -> UnownedSerialExecutor { UnownedSerialExecutor(ordinary: self) }

    // A page has one thread: whatever runs is on it.
    func isIsolatingCurrentContext() -> Bool? { true }
    func checkIsolated() {}

    /// Seconds on the page's clock, since it opened.
    var now: Double {
        get throws(JSException) { try pagePerformance.now() / 1000 }
    }

    /// Waits for the page's next frame: whoever waits goes on just before the page draws.
    nonisolated(nonsending) func frame() async {
        await withCheckedContinuation { (next: CheckedContinuation<Void, Never>) in
            _ = JSObject.global.requestAnimationFrame!(
                JSOneshotClosure { _ in
                    next.resume()
                    return .undefined
                })
        }
    }
}

/// The page's own clock, in milliseconds since it opened, and its call before each time it draws.
@JSClass struct PagePerformance {
    @JSFunction func now() throws(JSException) -> Double
}

@JSGetter(jsName: "performance", from: .global) var pagePerformance: PagePerformance
