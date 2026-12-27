import AppKit
import WebKit

// Plays one of the pages in this folder in Safari's engine, in a window off the screen's edge, and says what its
// page and graphics processes hold in memory while it plays and how many frames a second the page draws.
//
//     swiftc -O -parse-as-library measure.swift -o measure
//     ./measure "$PWD/bounce-blink.html" "$PWD/../.."
//
// The second path is a folder the page may read from: the repository, for the font the hand-written pages use.
func mb(_ pid: Int32) -> Double {
    var i = rusage_info_v4()
    let r = withUnsafeMutablePointer(to: &i) {
        $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
    }
    return r == 0 ? Double(i.ri_phys_footprint) / 1_048_576 : -1
}
@main struct M {
    @MainActor static func main() async throws {
        let a = CommandLine.arguments
        let c = WKWebViewConfiguration()
        c.websiteDataStore = .nonPersistent()
        let v = WKWebView(frame: CGRect(x: 0, y: 0, width: 960, height: 540), configuration: c)
        let w = NSWindow(contentRect: v.frame, styleMask: .borderless, backing: .buffered, defer: false)
        w.contentView = v
        w.setFrameOrigin(NSPoint(x: -4000, y: 0))
        w.orderBack(nil)
        let q = NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")
        if v.responds(to: q) {
            typealias F = @convention(c) (AnyObject, Selector, Bool) -> Void
            unsafeBitCast(v.method(for: q), to: F.self)(v, q, false)
        }
        let d = NSSelectorFromString("_setOverrideDeviceScaleFactor:")
        if v.responds(to: d) {
            typealias F = @convention(c) (AnyObject, Selector, CGFloat) -> Void
            unsafeBitCast(v.method(for: d), to: F.self)(v, d, 2)
        }
        v.loadFileURL(URL(filePath: a[1]), allowingReadAccessTo: URL(filePath: a[2]))
        for _ in 0..<100 {
            try await Task.sleep(for: .milliseconds(50))
            if !v.isLoading { break }
        }
        func pid(_ k: String) -> Int32 {
            v.responds(to: NSSelectorFromString(k)) ? ((v.value(forKey: k) as? NSNumber)?.int32Value ?? 0) : 0
        }
        let web = pid("_webProcessIdentifier")
        let gpu = pid("_gpuProcessIdentifier")
        // frames, counted in the page while it plays for 12 seconds
        let frames = Task {
            try await v.callAsyncJavaScript(
                """
                const paint = performance.getEntriesByName('first-contentful-paint')[0], nav = performance.getEntriesByType('navigation')[0];
                return await new Promise(done => { let n = 0, slow = 0, worst = 0, t0 = performance.now(), last = t0; const f = () => { const t = performance.now(), d = t - last; last = t; n++; if (d > 25) slow++; worst = Math.max(worst, d);
                    if (t - t0 > 12000) done(JSON.stringify({ fps: +(1000 * n / (t - t0)).toFixed(1), slow, worstMs: Math.round(worst), firstShownMs: paint ? Math.round(paint.startTime) : null, loadedMs: Math.round(nav.loadEventEnd), elements: document.querySelectorAll('*').length, textSelectable: !!document.querySelector('text, .chip') })); else requestAnimationFrame(f); }; requestAnimationFrame(f); });
                """, arguments: [:], contentWorld: .defaultClient) as? String
        }
        var sums: [Int] = []
        var pages: [Int] = []
        var graphics: [Int] = []
        for _ in 0..<26 {
            try await Task.sleep(for: .milliseconds(500))
            let (p, g) = (Int(mb(web)), gpu > 0 ? Int(mb(gpu)) : 0)
            sums.append(p + g)
            pages.append(p)
            graphics.append(g)
        }
        func middle(_ x: [Int]) -> Int { x.sorted()[x.count / 2] }
        let late = Array(sums[6...])
        print(
            "memory both together: middle \(middle(late)) MB, most \(sums.max()!) MB (page middle \(middle(Array(pages[6...]))), graphics middle \(middle(Array(graphics[6...])))) | \(try await frames.value ?? "-")"
        )
        exit(0)
    }
}
