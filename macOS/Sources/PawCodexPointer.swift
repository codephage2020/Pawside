import AppKit
import SwiftUI
#if PAW_DEVELOPMENT
import os
private let pointerLog = Logger(subsystem: "local.pawside.pointer", category: "gesture")
#endif

/// Codex's macOS Computer Use helper draws its own small, transparent window.
/// The pilot recognizes that one surface only. A different helper or layout
/// keeps its original pointer. Window discovery uses public metadata only.
struct PawCodexHotspot: Sendable, Equatable {
    static let surfaceSize = CGSize(width: 126, height: 126)
    static let surfaceName = "Software Cursor"
    let owner: pid_t
    let window: CGWindowID
    let level: Int
    var point: CGPoint // global Quartz points, origin at the top of display 1

    init?(metadata: [String: Any], sources: Set<pid_t>) {
        guard let owner = metadata[kCGWindowOwnerPID as String] as? pid_t, sources.contains(owner),
              let id = metadata[kCGWindowNumber as String] as? CGWindowID, id != kCGNullWindowID,
              metadata[kCGWindowIsOnscreen as String] as? Bool == true,
              let layer = metadata[kCGWindowLayer as String] as? Int,
              layer == 0 || layer == Int(CGWindowLevelForKey(.floatingWindow)) ||
                  layer == Int(CGWindowLevelForKey(.overlayWindow)),
              let opacity = metadata[kCGWindowAlpha as String] as? Double, opacity > 0,
              let rectangle = metadata[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation: rectangle as CFDictionary),
              bounds.size == Self.surfaceSize,
              (metadata[kCGWindowName as String] as? String).map({ $0.isEmpty || $0 == Self.surfaceName }) ?? true,
              bounds.midX.isFinite, bounds.midY.isFinite else { return nil }
        self.owner = owner
        self.level = layer
        window = id
        point = CGPoint(x: bounds.midX, y: bounds.midY)
    }

    /// Long-lived helpers can retain faded cursor windows at normal level.
    /// Prefer an owner's elevated surfaces and use normal windows only when
    /// that helper has no floating or overlay cursor.
    static func selectActive(_ samples: [Self]) -> [Self] {
        let elevated = Set(samples.filter { $0.level > 0 }.map(\.owner))
        return samples.filter { $0.level > 0 || !elevated.contains($0.owner) }
    }

    /// Old sessions can leave a transparent window at exactly the same
    /// location. Break ties with the target of a previous press, then the
    /// most recently moving cursor. Never wake a sleeper just for its z-order.
    static func matching(_ samples: [Self], owner: pid_t, target: pid_t, at point: CGPoint,
                         recent: (CGWindowID) -> (pid_t?, TimeInterval)?) -> Self? {
        var best: Self?
        var rank = (Double.infinity, 0, 0.0)
        for spot in samples where spot.owner == owner {
            let distance = hypot(spot.point.x - point.x, spot.point.y - point.y)
            guard distance <= 2 else { continue }
            let last = recent(spot.window)
            let score = (Double(distance), target > 0 && last?.0 == target ? 0 : 1, -(last?.1 ?? -1))
            if score < rank { best = spot; rank = score }
        }
        return best
    }

    func placement(displays: [CGRect]) -> (center: CGPoint, flipped: Bool?, below: Bool, screen: CGRect)? {
        Self.placement(of: point, displays: displays)
    }

    static func placement(of point: CGPoint, displays: [CGRect]) -> (center: CGPoint, flipped: Bool?, below: Bool, screen: CGRect)? {
        guard let primary = displays.first else { return nil }
        // Hit-test in Quartz coordinates so y == 0 belongs to the top row.
        for screen in displays {
            let quartz = CGRect(x: screen.minX, y: primary.maxY - screen.maxY,
                                width: screen.width, height: screen.height)
            if quartz.contains(point) {
                return (CGPoint(x: point.x, y: primary.maxY - point.y),
                        point.x - quartz.minX < 70 ? true : quartz.maxX - point.x < 70 ? false : nil,
                        point.y - quartz.minY < 70, screen)
            }
        }
        return nil
    }
}

/// A helper can leave several pointer windows alive, even after their pixels
/// have faded. A change in z-order alone is not a new pointer movement.
struct PawCodexMovement {
    private var previous = [CGWindowID: PawCodexHotspot]()
    private var active = Set<CGWindowID>()
    private var visible = Set<CGWindowID>()

    mutating func changes(in samples: [PawCodexHotspot]) -> [PawCodexHotspot] {
        // A Space switch can temporarily hide every window. Remember the last
        // positions so returning to a Space does not wake stale helpers.
        defer {
            visible = Set(samples.map(\.window))
            if previous.count > 64 {
                previous.removeAll(keepingCapacity: true)
                active.formIntersection(visible)
            }
            for spot in samples { previous[spot.window] = spot }
        }
        var changed = [PawCodexHotspot]()
        for spot in samples {
            if let old = previous[spot.window], old.owner == spot.owner {
                let returned = !visible.contains(spot.window) && active.contains(spot.window)
                guard returned || old.point != spot.point || (old.level == 0 && spot.level > 0) else { continue }
            } else if spot.level == 0 { continue }
            active.insert(spot.window)
            changed.append(spot)
        }
        return changed
    }
}

private actor CodexPointerLocator {
    private var known = [CGWindowID]()
    private var rescan = ContinuousClock.now
    private var accessCheck = ContinuousClock.now
    private var mayObserve = false
    private var mayListen = false
    private var checkedAccess = false

    private func setAccess(observe: Bool, listen: Bool) {
        if observe != mayObserve || listen != mayListen { rescan = .now }
        mayObserve = observe
        mayListen = listen
    }
    private var helpers = [NSRunningApplication]()

    func read(force: Bool) -> (samples: [PawCodexHotspot], sources: Set<pid_t>, refreshed: Bool,
                               mayObserve: Bool, mayListen: Bool) {
        let now = ContinuousClock.now
        let refresh = force || now >= rescan
        if refresh {
            helpers = NSRunningApplication.runningApplications(withBundleIdentifier: "com.openai.sky.CUAService")
            rescan = now.advanced(by: .milliseconds(helpers.isEmpty ? 225 : 280))
            // Permission preflights can take an entire frame. Do them off
            // the UI thread and never ask for access during pointer motion.
            if !helpers.isEmpty && now >= accessCheck {
                accessCheck = now.advanced(by: .seconds(5))
                if !checkedAccess {
                    // Install the listener on the very first read after wake.
                    // This actor already runs off the main thread.
                    checkedAccess = true
                    setAccess(observe: AXIsProcessTrusted(), listen: CGPreflightListenEventAccess())
                } else {
                    Task.detached(priority: .utility) { [weak self] in
                        await self?.setAccess(observe: AXIsProcessTrusted(), listen: CGPreflightListenEventAccess())
                    }
                }
            }
        }
        let pids = Set(helpers.filter { !$0.isTerminated }.map(\.processIdentifier))
        guard !pids.isEmpty else { known = []; return ([], [], refresh, false, false) }
        let list: [[String: Any]]?
        if !refresh && !known.isEmpty {
            // The window server takes raw CGWindowIDs in this CFArray. Batch
            // them into one read, even when multiple agents are running.
            var keys = known.map { UnsafeRawPointer(bitPattern: UInt($0)) }
            let ids = CFArrayCreate(nil, &keys, keys.count, nil)
            list = CGWindowListCreateDescriptionFromArray(ids) as? [[String: Any]]
        } else {
            list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                              kCGNullWindowID) as? [[String: Any]]
        }
        let candidates = list?.compactMap { PawCodexHotspot(metadata: $0, sources: pids) } ?? []
        known = candidates.map(\.window)
        let samples = PawCodexHotspot.selectActive(candidates)
        return (samples, pids, refresh, mayObserve, mayListen)
    }
}

/// AX movement often precedes the new WindowServer bounds by one frame.
/// Bind an element only after its position unambiguously matches a verified
/// cursor from the same helper. Never assign a different agent by proximity.
struct PawCodexPositions<Element: Hashable> {
    private struct Move {
        let owner: pid_t
        let point: CGPoint
        let time: TimeInterval
        var window: CGWindowID?
        var synced = false
        var wasHidden = false
    }
    private var moves = [Element: Move]()

    mutating func receive(_ element: Element, owner: pid_t, point: CGPoint, at now: TimeInterval) -> CGWindowID? {
        guard point.x.isFinite, point.y.isFinite else { return nil }
        if moves.count >= 64 && moves[element] == nil { moves.removeAll(keepingCapacity: true) }
        let old = moves[element]
        let window = old?.owner == owner ? old?.window : nil
        moves[element] = Move(owner: owner, point: point, time: now, window: window)
        return window
    }

    func anticipated(_ id: CGWindowID, at now: TimeInterval) -> Bool {
        // A confirmed sample can give way to the next stride after one
        // refresh. Wait longer for a notification that is still ahead.
        moves.values.contains { $0.window == id && now - $0.time < ($0.synced ? 0.014 : 0.042) }
    }

    mutating func align(_ samples: [PawCodexHotspot], at now: TimeInterval) -> [PawCodexHotspot] {
        var result = samples
        for (key, move) in moves {
            let fresh = now - move.time < 0.042
            if let id = move.window {
                // Offscreen windows drop out of the list during a Space change.
                // Retain the binding so the first step back can arrive early.
                guard let i = samples.firstIndex(where: { $0.window == id }) else {
                    moves[key]?.synced = true
                    moves[key]?.wasHidden = true
                    continue
                }
                guard samples[i].owner == move.owner else {
                    moves.removeValue(forKey: key)
                    continue
                }
                if samples[i].point == move.point {
                    moves[key]?.synced = true
                } else if fresh && !move.synced {
                    result[i].point = move.point
                }
            } else if now - move.time > 0.3 {
                moves.removeValue(forKey: key)
            } else {
                let atPoint = samples.filter { $0.owner == move.owner && $0.point == move.point }
                if atPoint.count == 1, let single = atPoint.first {
                    // Reordering the same panel back onscreen can give it
                    // a new AX element. Only replace an offscreen binding,
                    // after WindowServer has verified the new position.
                    if let old = moves.first(where: { $0.value.window == single.window }) {
                        guard old.value.wasHidden else { continue }
                        moves.removeValue(forKey: old.key)
                    }
                    moves[key]?.window = single.window
                    moves[key]?.synced = true
                }
            }
        }
        return result
    }
}

/// Use the helper's own geometry notifications when Accessibility has already
/// been granted. A missing or slow notification falls back to window polling.
@MainActor private final class CodexPointerSignals: NSObject {
    private let pulse: AsyncStream<Void>.Continuation
    private var observers = [pid_t: AXObserver]()
    private var rescan = false
    private var discoveryUntil: TimeInterval = 0
    private var activeUntil: TimeInterval = 0
    var positions = PawCodexPositions<AXUIElement>()
    var onMove: ((CGWindowID?, pid_t, CGPoint, Bool) -> Void)?

    var isMoving: Bool { CACurrentMediaTime() < activeUntil }
    var observing: Bool { !observers.isEmpty }

    init(_ pulse: AsyncStream<Void>.Continuation) {
        self.pulse = pulse
        super.init()
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(applicationLaunched(_:)),
                              name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            workspace.addObserver(self, selector: #selector(workspaceChanged), name: name, object: nil)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(workspaceChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    @objc private func applicationLaunched(_ note: Notification) {
        let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        if app?.bundleIdentifier == "com.openai.sky.CUAService" { wake(rescan: true) }
    }

    @objc private func workspaceChanged() { wake(rescan: true) }

    func wake(rescan: Bool = false) {
        activeUntil = CACurrentMediaTime() + 0.055
        self.rescan = self.rescan || rescan
        pulse.yield()
    }

    func consumeRescan() -> Bool {
        defer { rescan = false }
        return rescan || CACurrentMediaTime() < discoveryUntil
    }

    private func moved(_ element: AXUIElement, created: Bool) {
        // A creation notification can arrive before the window is onscreen.
        if created { discoveryUntil = CACurrentMediaTime() + 0.045 }
        defer { wake(rescan: created) }
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success, observers[pid] != nil,
              AXUIElementSetMessagingTimeout(element, 0.008) == .success else { return }
        let attributes = [kAXTitleAttribute, kAXSizeAttribute, kAXPositionAttribute]
        var batch: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(element, attributes as CFArray, [], &batch) == .success,
              let batch, CFArrayGetCount(batch) == attributes.count else { return }
        let fields = batch as NSArray
        var size = CGSize.zero, origin = CGPoint.zero
        guard fields[0] as? String == PawCodexHotspot.surfaceName,
              CFGetTypeID(fields[1] as CFTypeRef) == AXValueGetTypeID(),
              CFGetTypeID(fields[2] as CFTypeRef) == AXValueGetTypeID(),
              AXValueGetValue(fields[1] as! AXValue, .cgSize, &size), size == PawCodexHotspot.surfaceSize,
              AXValueGetValue(fields[2] as! AXValue, .cgPoint, &origin) else { return }
        let point = CGPoint(x: origin.x + size.width / 2, y: origin.y + size.height / 2)
        let window = positions.receive(element, owner: pid, point: point, at: CACurrentMediaTime())
        if window != nil || created {
            onMove?(window, pid, point, created)
        }
    }

    func watch(_ pids: Set<pid_t>) {
        if pids.isEmpty { positions = PawCodexPositions() }
        for (pid, observer) in observers where !pids.contains(pid) {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
            observers.removeValue(forKey: pid)
        }
        for pid in pids where observers[pid] == nil {
            let app = AXUIElementCreateApplication(pid)
            var result: AXObserver?
            guard AXObserverCreate(pid, { _, element, notification, refcon in
                guard let refcon else { return }
                let events = Unmanaged<CodexPointerSignals>.fromOpaque(refcon).takeUnretainedValue()
                let newWindow = notification as String == kAXWindowCreatedNotification
                MainActor.assumeIsolated { events.moved(element, created: newWindow) }
            }, &result) == .success, let observer = result else { continue }
            AXUIElementSetMessagingTimeout(app, 0.04)
            let context = Unmanaged.passUnretained(self).toOpaque()
            guard AXObserverAddNotification(observer, app, kAXMovedNotification as CFString, context) == .success
                else { continue }
            AXObserverAddNotification(observer, app, kAXWindowCreatedNotification as CFString, context)
            CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
            observers[pid] = observer
            // Prime matching for windows that predate this observer. The
            // movement filter still keeps inactive windows asleep.
            var existing: CFArray?
            if AXUIElementCopyAttributeValues(app, kAXWindowsAttribute as CFString, 0, 64, &existing) == .success,
               let windows = existing as? [AXUIElement] {
                // Long-lived helpers retain many transparent cursors. Limit
                // each pass so a slow window won't delay the first movement.
                Task { [weak self] in
                    var start = CACurrentMediaTime()
                    for element in windows {
                        guard let self, self.observers[pid] === observer else { return }
                        self.moved(element, created: false)
                        if CACurrentMediaTime() - start > 0.003 {
                            await Task.yield()
                            start = CACurrentMediaTime()
                        }
                    }
                }
            }
        }
    }

    func stop() {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        NotificationCenter.default.removeObserver(self)
        watch([])
        pulse.finish()
    }
}

/// Mouse button transitions dispatched directly to the target application by
/// Computer Use reach the annotated session tap. Normal global AppKit monitors
/// miss them. Filter by source *before* reading positions. Never request keys,
/// pointer movement or scroll events. The callback runs on the main run loop.
@MainActor private final class CodexPointerButtons {
    struct Key: Hashable {
        let helper: pid_t
        let target: pid_t
        let button: Int64
    }
    struct Sample {
        let key: Key
        let input: PawCodexGesture.Input
        let point: CGPoint
        let time: TimeInterval
    }
    private var sources = Set<pid_t>()
    private var port: CFMachPort?
    private var queue: [Sample] = []
    var onInput: ((Bool) -> Void)?
    var onInterrupted: (() -> Void)?

    func watch(_ pids: Set<pid_t>) {
        if pids.isEmpty { stop(); return }
        if let port, !CFMachPortIsValid(port) || !CGEvent.tapIsEnabled(tap: port) { stop() }
        sources = pids
        guard port == nil else { return }
        let types: [CGEventType] = [.leftMouseDown, .leftMouseDragged, .leftMouseUp,
                                    .rightMouseDown, .rightMouseDragged, .rightMouseUp,
                                    .otherMouseDown, .otherMouseDragged, .otherMouseUp]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(tap: .cgAnnotatedSessionEventTap, place: .tailAppendEventTap,
            options: .listenOnly, eventsOfInterest: mask, callback: { _, type, event, context in
                if let context {
                    let monitor = Unmanaged<CodexPointerButtons>.fromOpaque(context).takeUnretainedValue()
                    MainActor.assumeIsolated { monitor.receive(type, event) }
                }
                return Unmanaged.passUnretained(event)
            }, userInfo: context) else { return }
        port = tap
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
    }

    private func receive(_ type: CGEventType, _ event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // Button-up may have been lost while the port was disabled.
            // Discard the entire gesture and reconnect on the next scan.
            stop()
            onInput?(true)
            return
        }
        let input: PawCodexGesture.Input
        switch type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown: input = .down
        case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged: input = .drag
        case .leftMouseUp, .rightMouseUp, .otherMouseUp: input = .up
        default: return
        }
        let helper = pid_t(clamping: event.getIntegerValueField(.eventSourceUnixProcessID))
        guard sources.contains(helper) else { return }
        #if PAW_DEVELOPMENT
        if input != .drag { pointerLog.debug("button \(String(describing: input), privacy: .public)") }
        #endif
        let key = Key(helper: helper, target: pid_t(clamping: event.getIntegerValueField(.eventTargetUnixProcessID)),
                      button: event.getIntegerValueField(.mouseEventButtonNumber))
        // Bounded, ephemeral buffer. Preserve the initial down and final up
        // even if the helper sends a long drag in one run-loop iteration.
        if queue.count >= 96 { queue.remove(at: queue.firstIndex { $0.input == .drag } ?? 0) }
        queue.append(Sample(key: key, input: input, point: event.location, time: CACurrentMediaTime()))
        onInput?(input == .down)
    }

    func drain(matching samples: [PawCodexHotspot], at now: TimeInterval,
               recent: (CGWindowID) -> (pid_t?, TimeInterval)?) -> [(Sample, PawCodexHotspot?)] {
        guard !queue.isEmpty else { return [] }
        // A click can precede the updated window list. Keep just that
        // button's events together until the cursor reaches its target.
        var waiting = Set<Key>()
        var pending = [Sample]()
        var ready = [(Sample, PawCodexHotspot?)]()
        for event in queue {
            if waiting.contains(event.key) { pending.append(event); continue }
            guard event.input == .down else { ready.append((event, nil)); continue }
            if let spot = PawCodexHotspot.matching(samples, owner: event.key.helper,
                                                  target: event.key.target, at: event.point, recent: recent) {
                ready.append((event, spot))
            } else if now - event.time < 0.4 {
                waiting.insert(event.key)
                pending.append(event)
            } else {
                #if PAW_DEVELOPMENT
                pointerLog.debug("unmatched press expired")
                #endif
            }
        }
        queue = pending
        return ready
    }

    func stop() {
        let old = port
        port = nil
        if let old { CFMachPortInvalidate(old) }
        sources = []
        queue = []
        if old != nil { onInterrupted?() }
    }

    deinit { if let port { CFMachPortInvalidate(port) } }
}

/// The two apps can commit either side of a display refresh. Keep the
/// previous point for an early signal, or lead a late sample by one stride.
/// Clicks and drags always use the actual target.
struct PawCodexStride {
    private var last: (point: CGPoint, time: TimeInterval)?
    private var previous: CGPoint?
    private var offset = CGPoint.zero

    mutating func observe(_ point: CGPoint, at now: TimeInterval) {
        previous = last?.point
        defer { last = (point, now) }
        guard let last, now > last.time, now - last.time < 0.065 else {
            offset = .zero
            return
        }
        let dx = point.x - last.point.x, dy = point.y - last.point.y
        let step = hypot(dx, dy)
        guard step > 1, step < 86 else { offset = .zero; return }
        let scale = min(1, 0.025 / (now - last.time), 42 / step)
        offset = CGPoint(x: dx * scale, y: dy * scale)
    }

    func preceding(at now: TimeInterval) -> CGPoint? {
        guard let last, now >= last.time, now - last.time < 0.022 else { return nil }
        return previous
    }

    // For consecutive short steps the helper sometimes gets two updates
    // ahead of WindowServer. Span the two positions closest to presentation.
    static func coverage(target: CGPoint, previous: CGPoint?, sampled: CGPoint?) -> (CGPoint, CGPoint?) {
        guard let sampled, sampled != target else { return (target, previous) }
        if let previous, previous != sampled,
           hypot(target.x - previous.x, target.y - previous.y) < 49,
           hypot(previous.x - sampled.x, previous.y - sampled.y) < 49,
           hypot(target.x - sampled.x, target.y - sampled.y) >= 49 {
            return (previous, sampled)
        }
        return (target, sampled)
    }

    func projected(at now: TimeInterval) -> CGPoint? {
        guard let last, now >= last.time, now - last.time < 0.035 else { return nil }
        return CGPoint(x: last.point.x + offset.x, y: last.point.y + offset.y)
    }
}

/// Each helper surface gets its own state. A click at the same pixel, or a
/// second agent operating another window, must work without a new movement.
@MainActor final class PawCodexPointer: NSObject {
    @MainActor private final class Track {
        var hotspot: PawCodexHotspot
        var gesture: PawCodexGesture
        var stride = PawCodexStride()
        var button: CodexPointerButtons.Key?
        var lastTarget: pid_t?
        let pet: CodexPointerOverlay
        let number: Int
        var footprint: CodexPointerOverlay?
        var changed: TimeInterval
        var sampledPoint: CGPoint?
        var anticipated = false
        var confirmBy: TimeInterval = 0
        #if PAW_DEVELOPMENT
        private var drawnPhase: PawCodexGesture.Phase?
        #endif

        init(_ spot: PawCodexHotspot, at now: TimeInterval, pet: CodexPointerOverlay, number: Int) {
            self.pet = pet
            self.number = number
            hotspot = spot
            gesture = PawCodexGesture(at: spot.point)
            changed = now
        }

        func hide() {
            pet.hide()
            footprint?.hide()
        }

        func anticipate(_ point: CGPoint, displays: [CGRect]) {
            let (next, previous) = PawCodexStride.coverage(target: point, previous: hotspot.point, sampled: sampledPoint)
            guard let previous, let start = PawCodexHotspot.placement(of: previous, displays: displays),
                  let target = PawCodexHotspot.placement(of: next, displays: displays) else { return }
            let overlay = footprint.flatMap { $0.isVisible ? $0 : nil } ?? pet
            overlay.follow(target.center, from: start.center)
        }

        func paint(_ art: CodexPointerArt, style: PawCodexPointerStyle, at now: TimeInterval,
                   screens: [CGRect], reduced: Bool, refresh: Bool) {
            gesture.expire(at: now)
            if !gesture.held { button = nil }
            guard let source = hotspot.placement(displays: screens) else { hide(); return }
            var frame = gesture.frame(at: now, reduced: reduced)
            let age = now - changed
            // The Mac helper can park its arrow at takeoff for the entire
            // drag. Leave a paw print there and run back after releasing.
            // A new helper movement always replaces the return immediately.
            if frame.phase == .idle && age > 0.9 && !reduced {
                let dx = hotspot.point.x - frame.point.x, dy = hotspot.point.y - frame.point.y
                let length = hypot(dx, dy)
                if length > 10 {
                    let t = min(1, (age - 0.9) / min(0.46, max(0.2, length / 820)))
                    let u = t * t * (3 - 2 * t)
                    frame = .init(point: CGPoint(x: frame.point.x + dx * u, y: frame.point.y + dy * u),
                                  phase: t < 1 ? .running : .idle, age: age - 0.9, left: dx < 0)
                }
            }
            let resting = frame.phase == .idle && age >= 1.05
            let target = resting ? source : PawCodexHotspot.placement(of: frame.point, displays: screens) ?? source
            let away = hypot(target.center.x - source.center.x, target.center.y - source.center.y) > 2
            // Use one composited surface for both ends of a drag. Only a
            // drag spanning two displays needs a second panel.
            let across = away && source.screen != target.screen
            let glyph = art.glyph(frame: frame, style: style, reduced: reduced,
                                  flipped: target.flipped, below: target.below,
                                  compact: resting, freePaws: away, pointer: number)
            var cover = away ? source.center : target.center
            var anchor: CGPoint?
            if anticipated, away || frame.phase == .running || frame.phase == .pulling {
                let (next, earlier) = PawCodexStride.coverage(target: hotspot.point,
                    previous: stride.preceding(at: now), sampled: sampledPoint)
                cover = PawCodexHotspot.placement(of: next, displays: screens)?.center ?? cover
                if let earlier { anchor = PawCodexHotspot.placement(of: earlier, displays: screens)?.center }
            } else if away || frame.phase == .running, !reduced,
               let point = stride.projected(at: now),
               let projected = PawCodexHotspot.placement(of: point, displays: screens) {
                cover = projected.center
                anchor = source.center
            }
            if across {
                let mark = footprint ?? CodexPointerOverlay()
                footprint = mark
                mark.show(art.footprint, at: cover, above: hotspot, refresh: refresh,
                          from: anchor, printGlyph: art.footprint)
            } else { footprint?.hide() }
            pet.show(glyph, at: away ? target.center : cover, above: hotspot, refresh: refresh,
                     from: across ? nil : anchor, printGlyph: art.footprint, parked: away && !across ? cover : nil)
            #if PAW_DEVELOPMENT
            if drawnPhase != frame.phase, pet.isVisible, glyph != nil {
                drawnPhase = frame.phase
                pointerLog.debug("draw \(self.number) \(String(describing: frame.phase), privacy: .public)")
            }
            #endif
        }
    }

    private let lead: () -> RosterSlot?
    private let wardrobeRevision: () -> Int
    private var observation: Task<Void, Never>?
    private var timer: DispatchSourceTimer?
    private var signals: CodexPointerSignals?
    private var tracks = [CGWindowID: Track]()
    private var verified = [PawCodexHotspot]()
    private var art: CodexPointerArt?
    private var spare: CodexPointerOverlay?
    // Keep the most recent panels warm through a Space transition. They are
    // ordered out immediately and carry no button state to the next Space.
    private var hidden = [CGWindowID: (spot: PawCodexHotspot, pet: CodexPointerOverlay, number: Int, until: TimeInterval)]()
    private let buttons = CodexPointerButtons()
    private var configuredStyle: PawCodexPointerStyle?
    private var suspended = Set<Notification.Name>()

    init(wardrobeRevision: @escaping () -> Int, lead: @escaping () -> RosterSlot?) {
        self.wardrobeRevision = wardrobeRevision
        self.lead = lead
        super.init()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            center.addObserver(self, selector: #selector(workspaceChanged(_:)), name: name, object: nil)
        }
        buttons.onInterrupted = { [weak self] in
            guard let self else { return }
            for track in self.tracks.values where track.gesture.held {
                track.button = nil
                track.gesture = PawCodexGesture(at: track.hotspot.point)
                track.changed = CACurrentMediaTime()
            }
        }
    }

    @objc private func workspaceChanged(_ note: Notification) {
        switch note.name {
        case NSWorkspace.didWakeNotification: suspended.remove(NSWorkspace.willSleepNotification)
        case NSWorkspace.screensDidWakeNotification: suspended.remove(NSWorkspace.screensDidSleepNotification)
        case NSWorkspace.sessionDidBecomeActiveNotification: suspended.remove(NSWorkspace.sessionDidResignActiveNotification)
        default: suspended.insert(note.name)
        }
        // A fresh locator, AX observer and event tap belong to the new
        // session. Never attach an old mouse-up to a newly created helper.
        restart()
    }

    private func clear() {
        buttons.stop()
        for track in tracks.values { track.hide() }
        tracks.removeAll()
        verified.removeAll()
        hidden.removeAll()
        spare = nil
        art = nil
    }

    func configure(_ style: PawCodexPointerStyle?) {
        configuredStyle = style
        restart()
    }

    private func restart() {
        observation?.cancel()
        observation = nil
        timer?.cancel()
        timer = nil
        signals?.stop()
        signals = nil
        clear()
        guard suspended.isEmpty, let style = configuredStyle else { return }
        let locator = CodexPointerLocator()
        // Coalesce while the locator is busy. A pending wake-up never waits
        // for the next scheduled poll, and an older read cannot land last.
        let (ticks, pulse) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let signals = CodexPointerSignals(pulse)
        self.signals = signals
        signals.onMove = { [weak self] window, owner, point, created in
            guard let self, let art = self.art, self.lead() == art.slot else { return }
            let id: CGWindowID
            if let window { id = window }
            else {
                // Only stage a returning pose for an exact, unique match.
                // Element binding and button input still require a live
                // WindowServer sample.
                let matches = self.hidden.values.filter { $0.spot.owner == owner && $0.spot.point == point }
                guard matches.count == 1, let match = matches.first else { return }
                id = match.spot.window
            }
            let screens = NSScreen.screens.map(\.frame)
            let returning = created && self.hidden[id] != nil
            if let track = self.tracks[id], track.hotspot.owner == owner {
                track.anticipate(point, displays: screens)
            } else if let spot = self.verified.first(where: { $0.window == id }) ?? (returning ? self.hidden[id]?.spot : nil),
                      spot.owner == owner, returning || spot.point != point {
                // A previously verified cursor can be ordered back in at
                // the same point. Reuse its panel on the creation signal
                // itself. Ordinary offscreen moves must stay hidden.
                let now = CACurrentMediaTime()
                let first = self.newTrack(spot, at: now)
                if returning { first.confirmBy = now + 0.042 }
                first.gesture.followSurface(point, at: now)
                first.hotspot.point = point
                first.paint(art, style: style, at: now, screens: screens,
                            reduced: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, refresh: true)
                self.tracks[id] = first
            }
        }
        buttons.onInput = { [weak signals] down in signals?.wake(rescan: down) }
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .userInteractive))
        self.timer = timer
        timer.setEventHandler { pulse.yield() }
        timer.activate()
        observation = Task(priority: .userInitiated) { [weak self] in
            defer {
                timer.cancel()
                signals.stop()
            }
            var cadence = 0
            var movement = PawCodexMovement()
            for await _ in ticks {
                guard !Task.isCancelled else { return }
                var delay = 240
                if let slot = self?.lead() {
                    let reading = await locator.read(force: signals.consumeRescan())
                    guard !Task.isCancelled, let self else { return }
                    if reading.refreshed || reading.sources.isEmpty {
                        self.buttons.watch(reading.mayListen ? reading.sources : [])
                    }
                    self.verified = reading.samples
                    let samples = signals.positions.align(reading.samples, at: CACurrentMediaTime())
                    let changes = movement.changes(in: samples)
                    let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                    if !reading.sources.isEmpty, self.art?.slot != slot {
                        self.art = CodexPointerArt(slot: slot)
                        self.art?.onReady = { [weak listener = signals] in listener?.wake(rescan: true) }
                    }
                    if style == .pet { self.art?.refreshLooks(self.wardrobeRevision()) }
                    self.update(samples, changes: changes, at: CACurrentMediaTime())
                    let now = CACurrentMediaTime()
                    if !self.tracks.isEmpty {
                        let screens = NSScreen.screens.map(\.frame)
                        if let art = self.art {
                            for (id, track) in self.tracks {
                                if !reading.refreshed && now - track.changed > 1.45 && !track.gesture.held { continue }
                                track.sampledPoint = reading.samples.first { $0.window == id }?.point
                                track.anticipated = signals.positions.anticipated(id, at: now)
                                track.paint(art, style: style, at: now, screens: screens,
                                            reduced: reduced, refresh: reading.refreshed)
                            }
                        }
                        let age = now - (self.tracks.values.map(\.changed).max() ?? 0)
                        if age < (signals.observing ? 0.22 : 0.38) { delay = 3 }
                        else if age < 1.42 { delay = 12 }
                        else { delay = signals.observing ? 65 : 30 }
                    } else if !reading.sources.isEmpty {
                        delay = samples.isEmpty ? 85 : 45
                    }
                    if reading.refreshed || reading.sources.isEmpty {
                        signals.watch(reading.mayObserve ? reading.sources : [])
                        if reading.sources.isEmpty {
                            self.art = nil
                            self.spare = nil
                            self.hidden.removeAll()
                        } else {
                            self.hidden = self.hidden.filter { $0.value.until > now }
                            if self.spare == nil { self.spare = CodexPointerOverlay() }
                        }
                    }
                } else {
                    self?.clear()
                    signals.watch([])
                    movement = PawCodexMovement()
                }
                guard self != nil, !Task.isCancelled else { return }
                if signals.isMoving { delay = min(delay, 3) }
                if delay != cadence {
                    cadence = delay
                    timer.schedule(deadline: .now() + .milliseconds(delay), repeating: .milliseconds(delay),
                                   leeway: .microseconds(delay < 10 ? 400 : 1500))
                }
            }
        }
        signals.wake(rescan: true)
    }

    private func newTrack(_ spot: PawCodexHotspot, at now: TimeInterval) -> Track {
        if let cached = hidden.removeValue(forKey: spot.window), cached.spot.owner == spot.owner, cached.until > now {
            return Track(spot, at: now, pet: cached.pet, number: cached.number)
        }
        // Reserve a returning pointer's outfit even if another agent appears
        // first while switching Spaces. Never use dictionary or z-order here.
        let occupied = Set(tracks.values.map(\.number) + hidden.values.filter { $0.until > now }.map(\.number))
        var number = 1
        while occupied.contains(number) { number += 1 }
        defer { spare = nil }
        return Track(spot, at: now, pet: spare ?? CodexPointerOverlay(), number: number)
    }

    private func update(_ samples: [PawCodexHotspot], changes: [PawCodexHotspot], at now: TimeInterval) {
        for (id, track) in tracks {
            if let current = samples.first(where: { $0.window == id && $0.owner == track.hotspot.owner }) {
                track.confirmBy = 0
                if !changes.contains(current) { track.hotspot = current }
            } else if now >= track.confirmBy {
                track.hide()
                if hidden.count < 4 { hidden[id] = (track.hotspot, track.pet, track.number, now + 6) }
                else if spare == nil { spare = track.pet }
                tracks.removeValue(forKey: id)
            }
        }
        for spot in changes {
            let track = tracks[spot.window] ?? newTrack(spot, at: now)
            let previous = track.hotspot.point
            track.hotspot = spot
            let phase = track.gesture.frame(at: now).phase
            if phase == .idle || phase == .running || phase == .pulling ||
                hypot(previous.x - spot.point.x, previous.y - spot.point.y) > 2 {
                track.stride.observe(spot.point, at: now)
                // A teleport lands in one compositor transaction. Put the
                // pet directly there, then play the running and tap poses.
                track.gesture.followSurface(spot.point, at: now)
                track.changed = now
            }
            tracks[spot.window] = track
        }
        let events = buttons.drain(matching: samples, at: now) { id in
            tracks[id].map { ($0.lastTarget, $0.changed) }
        }
        for (event, spot) in events {
            let track: Track
            if let spot {
                track = tracks[spot.window] ?? newTrack(spot, at: now)
                tracks[spot.window] = track
                track.stride = PawCodexStride()
                track.button = event.key
                track.lastTarget = event.key.target
            } else {
                guard let held = tracks.values.first(where: { $0.button == event.key }) else { continue }
                track = held
            }
            track.gesture.send(event.input, to: event.point, at: now)
            if event.input == .up { track.button = nil }
            track.changed = now
        }
    }
}
