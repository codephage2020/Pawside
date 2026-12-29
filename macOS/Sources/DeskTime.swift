import AppKit

// Independent from the animation loop, so hiding a pet never pauses a round.
final class DeskTime: NSObject {
    private var journal = PawJournal()
    private weak var item: NSStatusItem?
    private var ticker: Timer?
    private var notice: NSPanel?
    private var test = false
    var picture: (() -> NSImage?)?
    var onChange: (() -> Void)?
    var onComplete: ((Int) -> Void)?

    var activeFocus: PawFocus? {
        guard let f = journal.focus, !f.credited else { return nil }
        return f
    }
    var isFocusing: Bool {
        guard let f = activeFocus else { return false }
        return !f.paused
    }
    var today: PawDay { journal.day(Date()) }
    var week: [PawDay] { journal.week(Date()) }

    func attach(_ status: NSStatusItem, testing: Bool) {
        item = status
        test = testing
        if !testing { journal = .load() }
        refresh()
    }
    func catchBubble() {
        journal.record(\.catches, at: Date())
        if !test { journal.save() }
        onChange?()
    }
    func recordPetting() {
        journal.record(\.pets, at: Date())
        if !test { journal.save() }
        onChange?()
    }
    func recordSnack() {
        journal.record(\.snacks, at: Date())
        if !test { journal.save() }
        onChange?()
    }
    func startFocus(minutes: Int) {
        notice?.orderOut(nil)
        change { $0.begin(minutes, at: $1) }
    }
    func toggleFocus() {
        change { $0.toggle($1) }
    }
    func endFocus() {
        change { $0.end($1) }
    }
    var tooltip: String {
        guard let timer = journal.focus, !timer.credited else { return "" }
        return (timer.paused ? " · 专注已暂停 " : " · 一起专注 ") + timer.clock(Date())
    }
    private func refresh(_ now: Date = Date()) {
        let completed = journal.settle(now)
        if completed && !test { journal.save() }
        if let focus = journal.focus, !focus.credited {
            let title = (focus.paused ? " Ⅱ " : " ") + focus.clock(now)
            item?.length = NSStatusItem.variableLength
            item?.button?.imagePosition = .imageLeading
            item?.button?.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            item?.button?.title = title
            if !focus.paused && ticker == nil {
                let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
                timer.fireDate = Date().addingTimeInterval(1)
                timer.tolerance = 0.08
                RunLoop.main.add(timer, forMode: .common)
                ticker = timer
            }
        } else {
            item?.button?.title = ""
            item?.button?.imagePosition = .imageOnly
            item?.length = NSStatusItem.squareLength
        }
        if journal.focus?.paused != false || journal.focus?.credited == true {
            ticker?.invalidate()
            ticker = nil
        }
        onChange?()
        if completed, let focus = journal.focus, !test, now.timeIntervalSince(focus.deadline) < 120 {
            onComplete?(focus.minutes)
            showBreak(focus.minutes)
        }
    }
    private func change(_ action: (inout PawJournal, Date) -> Void) {
        let now = Date()
        refresh(now)
        action(&journal, now)
        if !test { journal.save() }
        refresh(now)
    }
    @objc private func start(_ sender: NSMenuItem) {
        notice?.orderOut(nil)
        change { $0.begin(sender.tag, at: $1) }
    }
    @objc private func toggle() {
        change { $0.toggle($1) }
    }
    @objc private func end() {
        change { $0.end($1) }
    }
    func menuItem() -> NSMenuItem {
        let now = Date()
        if let focus = journal.focus, !focus.credited, focus.remaining(now) <= 0 { refresh(now) }
        let menu = NSMenu(title: "一起专注")
        func command(_ title: String, _ action: Selector, _ symbol: String, minutes: Int = 0) {
            let entry = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            entry.target = self
            entry.tag = minutes
            entry.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        }
        if let focus = journal.focus, !focus.credited {
            menu.addItem(withTitle: "\(focus.minutes) 分钟 · 还剩 \(focus.clock(now))", action: nil, keyEquivalent: "")
            command(focus.paused ? "继续专注" : "暂停专注", #selector(toggle), focus.paused ? "play.fill" : "pause.fill")
            command("结束本轮", #selector(end), "stop.fill")
        } else {
            for mins in [15, 25, 45] {
                command("专注 \(mins) 分钟", #selector(start(_:)), "timer", minutes: mins)
            }
        }
        menu.addItem(.separator())
        let today = journal.day(now)
        let total: (minutes:Int, bubbles:Int) = journal.week(now).reduce((0, 0)) { ($0.0 + $1.minutes, $0.1 + $1.catches) }
        menu.addItem(withTitle: "今天  ·  \(today.rounds) 轮  \(today.minutes) 分钟  \(today.catches) 个泡泡", action:nil, keyEquivalent:"")
        menu.addItem(withTitle: "近七天  ·  \(total.minutes) 分钟  \(total.bubbles) 个泡泡", action:nil, keyEquivalent:"")
        let parent = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
        parent.image = NSImage(systemSymbolName: "timer", accessibilityDescription: nil)
        parent.submenu = menu
        return parent
    }
    private func showBreak(_ minutes: Int) {
        guard let area = (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main)?.visibleFrame else { return }
        notice?.orderOut(nil)
        let rect = CGRect(x: area.maxX - 304, y: area.maxY - 102, width: 288, height: 86)
        let p = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.ignoresMouseEvents = true
        p.hidesOnDeactivate = false
        p.level = .floating
        p.collectionBehavior = [.transient, .moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
        let card = NSView(frame: NSRect(origin: .zero, size: rect.size))
        card.wantsLayer = true
        card.layer?.cornerRadius = 24
        card.layer?.backgroundColor = rgb(0xece7df).cgColor
        card.layer?.borderWidth = 1.2
        card.layer?.borderColor = NSColor.white.withAlphaComponent(0.75).cgColor
        let photo = NSImageView(frame: NSRect(x: 9, y: 7, width: 72, height: 72))
        photo.image = picture?()
        card.addSubview(photo)
        for (i, title) in ["一起专注了 \(minutes) 分钟", "起来伸个懒腰吧"].enumerated() {
            let label = NSTextField(labelWithString: title)
            label.font = NSFont.systemFont(ofSize: i == 0 ? 15.5 : 12.5, weight: i == 0 ? .bold : .medium)
            label.textColor = rgb(i == 0 ? 0x332218 : 0x6b5445)
            label.frame = NSRect(x: 88, y: i == 0 ? 43 : 17, width: 194, height: 24)
            card.addSubview(label)
        }
        p.contentView = card
        notice = p
        p.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 7) { [weak self, weak p] in
            p?.orderOut(nil)
            if self?.notice === p { self?.notice = nil }
        }
    }
}
