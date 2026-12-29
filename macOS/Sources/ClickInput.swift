import AppKit

// Installed, sampled and removed on the main thread. A down event can
// request a draw immediately, independently of the idle animation clock.
final class ClickInput {
    struct Hit {
        let point: CGPoint
        let time: Double
        let count: Int
        let button: Int
        var correction = false
    }

    var trackTyping=false {didSet {if !trackTyping {controlKeyCount=nil}}}
    var onPress: (() -> Void)?
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var wakeMonitor: Any?
    private var running = false
    private var openMenus = 0
    var trackingMenu: Bool { openMenus > 0 }
    private(set) var controlKeyCount: UInt32?
    private(set) var scrollBaseline = -Double.infinity
    private var presses = PressBuffer(since: .infinity)

    func start() {
        reset()
        guard !running else { return }
        running = true
        let down: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: down) { [weak self] event in
            guard let self, self.running, self.openMenus == 0 else { return }
            guard (0...2).contains(event.buttonNumber) else { self.reset(); return }
            // Global AppKit coordinates, including displays left of or below the primary.
            let point = event.cgEvent?.unflippedLocation ?? event.locationInWindow
            let hit = Hit(point: point, time: event.timestamp,
                          count: max(1, event.clickCount), button: event.buttonNumber)
            if self.presses.record(hit) { self.onPress?() }
        }

        // The session-wide fallback also sees clicks on our own studio and
        // status item. Invalidate them before they can trigger a chase.
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: down.union(.scrollWheel)) { [weak self] event in
            if event.type == .scrollWheel { self?.scrollBaseline = ProcessInfo.processInfo.systemUptime }
            else { self?.reset() }
            return event
        }
        // Menus use a nested tracking loop that can bypass the local monitor.
        for name in [NSMenu.didBeginTrackingNotification, NSMenu.didEndTrackingNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(menuTracking), name: name, object: nil)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(controlResigned),
                                               name: NSWindow.didResignKeyNotification, object: nil)
    }

    // A shortcut can close a window or dismiss a menu between display ticks.
    // Track only the count, leaving the first external click available.
    @objc private func controlResigned(_ notification: Notification) {
        guard trackTyping else {return}
        controlKeyCount = CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown)
    }

    @objc private func menuTracking(_ notification: Notification) {
        openMenus = max(0, openMenus + (notification.name == NSMenu.didBeginTrackingNotification ? 1 : -1))
        controlResigned(notification)
        reset()
    }

    func reset() {
        scrollBaseline = ProcessInfo.processInfo.systemUptime
        presses = PressBuffer(since: scrollBaseline)
    }

    // At 12 Hz a short scroll could otherwise fall between two polls. Listen
    // only until the first movement and use the same immediate input path as a tap.
    func wakeOnMotion(_ enabled: Bool) {
        if enabled && running {
            guard wakeMonitor == nil else { return }
            wakeMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .scrollWheel,
                .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]) { [weak self] _ in
                guard let self, self.wakeMonitor != nil, self.openMenus == 0 else { return }
                self.wakeOnMotion(false)
                self.onPress?()
            }
        } else if let wakeMonitor {
            NSEvent.removeMonitor(wakeMonitor)
            self.wakeMonitor = nil
        }
    }

    func stop() {
        guard running else { return }
        running = false
        wakeOnMotion(false)
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        globalMonitor = nil
        localMonitor = nil
        NotificationCenter.default.removeObserver(self)
        openMenus = 0
        controlKeyCount = nil
        reset()
    }

    deinit { stop() }

    func sample(now: Double, point: CGPoint) -> Hit? {
        guard running, openMenus == 0 else { return nil }
        // A brief click can be fully released between frames. Read only the
        // time of the last down, never interpreting a button release as a tap.
        let pollTime = ProcessInfo.processInfo.systemUptime
        var newest = -Double.infinity, button = 0
        for (index, type) in [CGEventType.leftMouseDown, .rightMouseDown, .otherMouseDown].enumerated() {
            let age = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: type)
            if age > 0, pollTime - age > newest { newest = pollTime - age; button = index }
        }
        return presses.sample(now: now, point: point, polled: newest, button: button,
                              interval: NSEvent.doubleClickInterval)
    }
}

private struct PressBuffer {
    private var pending: ClickInput.Hit?
    private var estimate: ClickInput.Hit?
    private var consumed: Double
    private var lastButton = -1, lastCount = 0
    // Polling and event timestamps can differ by the time spent in a frame.
    private let tolerance = 0.008

    init(since time: Double) { consumed = time }

    @discardableResult mutating func record(_ hit: ClickInput.Hit) -> Bool {
        // A display tick can win the race with AppKit. Refine its location
        // without counting the same down twice or restarting the animation.
        if let estimate, hit.button==estimate.button, abs(hit.time-estimate.time)<=tolerance {
            self.estimate=nil
            guard pending == nil, estimate.point != hit.point else {return false}
            var precise=hit
            precise.correction=true
            pending=precise
            return true
        }
        guard hit.time > consumed + (hit.button == lastButton ? tolerance : 0) else { return false }
        if let pending, hit.time + (hit.button == pending.button ? tolerance : 0) < pending.time { return false }
        pending = hit
        estimate=nil
        return true
    }

    mutating func sample(now: Double, point: CGPoint, polled: Double,
                         button: Int, interval: @autoclosure () -> Double) -> ClickInput.Hit? {
        let recentButton = pending?.button ?? lastButton
        let margin = recentButton == button || recentButton == -1 ? tolerance : 0
        if now - polled < 0.1, polled > (pending?.time ?? consumed) + margin {
            let count = button == lastButton && polled - consumed < interval() ? lastCount + 1 : 1
            estimate = ClickInput.Hit(point: point, time: polled, count: count, button: button)
            pending = estimate
        }
        guard let hit = pending else { return nil }
        pending = nil
        consumed = max(consumed,hit.time)
        lastButton = hit.button
        lastCount = hit.count
        return now - hit.time < 0.2 ? hit : nil
    }
}
