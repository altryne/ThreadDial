import AppKit
import WebKit

// Feed the real events directly to two local, invisible test surfaces. No
// system-wide events, mouse movement, network or browser session required.
@main struct ScrollSmoke {
    private final class Feed: NSView { override var isFlipped: Bool { true } }

    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                try await run()
                exit(0)
            } catch {
                print("Scroll check failed", error)
                exit(1)
            }
        }
        app.run()
    }

    @MainActor private static func run() async throws {
        guard let screen = NSScreen.screens.first else { throw MicroError("Display required") }
        let bounds = CGRect(x: 0, y: 0, width: 740, height: 540)
        let win = NSPanel(
            contentRect: bounds, styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered, defer: false)
        win.alphaValue = 0
        win.ignoresMouseEvents = true
        let scroll = NSScrollView(frame: bounds)
        scroll.documentView = Feed(frame: CGRect(x: 0, y: 0, width: 700, height: 5000))
        scroll.hasVerticalScroller = true
        win.contentView = scroll
        win.orderBack(nil)
        scroll.layoutSubtreeIfNeeded()
        try await Task.sleep(nanoseconds: 150_000_000)
        scroll.contentView.scroll(to: CGPoint(x: 0, y: 510))

        let target = WheelTarget(
            point: CGPoint(x: bounds.midX, y: screen.frame.maxY - bounds.midY),
            available: bounds.height)
        func check(_ name: String, _ surface: NSView, offset: () async throws -> Int) async throws {
            var expected = try await offset()
            for (step, mode, change) in [
                (1, DialMode.appScroll, -108), (-1, .appScroll, 108),
                (1, .scroll, 108), (-1, .scroll, -108),
            ] {
                guard let cg = target.event(step, speed: .lines, mode: mode) else {
                    throw MicroError("Missing wheel")
                }
                let id = Int64(win.windowNumber)
                cg.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: id)
                cg.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: id)
                guard let event = NSEvent(cgEvent: cg) else { throw MicroError("Invalid wheel") }
                surface.scrollWheel(with: event)
                expected += change
                var actual = try await offset()
                for _ in 0..<40 {
                    if actual == expected { break }
                    try await Task.sleep(nanoseconds: 25_000_000)
                    actual = try await offset()
                }
                guard actual == expected else {
                    throw MicroError("\(name) reached \(actual), expected \(expected)")
                }
            }
            print("\(name) verified reversed app scrolling and unchanged T3 scrolling in both directions.")
        }
        try await check("AppKit", scroll) { Int(scroll.contentView.bounds.minY) }

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: bounds, configuration: config)
        win.contentView = web
        let html =
            "<!doctype html><style>body{margin:0}nav{position:fixed}article{height:260px}</style>"
            + "<nav>Home</nav><main>" + String(repeating: "<article>Post</article>", count: 55) + "</main>"
        web.loadHTMLString(html, baseURL: nil)
        for _ in 0..<80 {
            try await Task.sleep(nanoseconds: 50_000_000)
            if !web.isLoading,
                let h = try? await web.evaluateJavaScript("document.body?.scrollHeight") as? NSNumber,
                h.intValue > 4000
            {
                break
            }
        }
        _ = try await web.evaluateJavaScript("window.scrollTo(0, 510); true")
        try await Task.sleep(nanoseconds: 200_000_000)
        try await check("WebKit", web) {
            guard let offset = try await web.evaluateJavaScript("window.scrollY") as? NSNumber else {
                throw MicroError("Local feed unavailable")
            }
            return offset.intValue
        }
    }
}
