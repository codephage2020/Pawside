import AppKit
import UniformTypeIdentifiers

// Also compiled independently by the audio importer tests.
private enum VoiceInk {
    static func pair(_ light: Int, _ dark: Int) -> NSColor {
        NSColor(name: nil) { appearance in
            let value = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(value >> 16)/255, green: CGFloat(value >> 8 & 255)/255,
                           blue: CGFloat(value & 255)/255, alpha: 1)
        }
    }
    static let paper = pair(0xfffcf8, 0x241f1b)
    static let text = pair(0x422b20, 0xfff3e8)
    static let hint = pair(0x775848, 0xdbc0b0)
    static let tint = pair(0xfff1e4, 0x402f26)
    static let accent = pair(0xb94714, 0xffa776)
    static let pressed = pair(0x9d390c, 0xef935d)
    static let onPrimary = pair(0xffffff, 0x362013)
    static let warning = pair(0xa02e1c, 0xff9c8e)
}

private final class VoiceWindow: NSWindow {
    var escape: (() -> Void)?
    override func cancelOperation(_ sender: Any?) { escape?() }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command,.option,.control,.shift])
        if attachedSheet == nil {
            if flags == .command && event.charactersIgnoringModifiers == "w" {
                performClose(nil)
                return true
            }
            if flags.isEmpty && event.keyCode == 53 {
                if !event.isARepeat { escape?() }
                return true
            }
        }
        return super.performKeyEquivalent(with: event)
    }
}

private final class VoiceChoice: NSPopUpButton {
    override var acceptsFirstResponder: Bool { isEnabled }
    override var canBecomeKeyView: Bool { isEnabled && !isHiddenOrHasHiddenAncestor }
}

private final class VoiceSegments: NSSegmentedControl {
    override var acceptsFirstResponder: Bool { isEnabled }
    override var canBecomeKeyView: Bool { isEnabled && !isHiddenOrHasHiddenAncestor }
}

private class VoiceButton: NSButton {
    override var acceptsFirstResponder: Bool { isEnabled }
    override var canBecomeKeyView: Bool { isEnabled && !isHiddenOrHasHiddenAncestor }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 49 && event.modifierFlags.intersection([.command,.option,.control]).isEmpty {
            if !event.isARepeat { performClick(nil) }
            return
        }
        super.keyDown(with: event)
    }
}

private final class VoiceApply: VoiceButton {
    override var focusRingMaskBounds: NSRect { bounds.insetBy(dx: 1,dy: 4) }
    private var pill: NSBezierPath {
        let rect = focusRingMaskBounds
        return NSBezierPath(roundedRect:rect,xRadius:rect.height/2,yRadius:rect.height/2)
    }
    override func drawFocusRingMask() { pill.fill() }
    override func draw(_ dirtyRect: NSRect) {
        let tint = isHighlighted ? VoiceInk.pressed : VoiceInk.accent
        (isEnabled ? tint : VoiceInk.tint).setFill()
        pill.fill()
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13, weight: .semibold),
            .foregroundColor: isEnabled ? VoiceInk.onPrimary : VoiceInk.hint]
        let label = title as NSString, size = label.size(withAttributes: attrs)
        label.draw(at: NSPoint(x: round(bounds.midX-size.width/2), y: round(bounds.midY-size.height/2)), withAttributes: attrs)
    }
}

private final class VoiceSurface: NSView {
    override var isFlipped: Bool { true }
    var onFile: ((URL) -> Void)?
    var acceptsDrop = true { didSet { if !acceptsDrop { highlighted = false } } }
    private var highlighted = false { didSet { needsDisplay = true } }
    private func file(_ info: NSDraggingInfo) -> URL? {
        guard acceptsDrop, info.draggingSourceOperationMask.contains(.copy),
              let items = info.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                  options: [.urlReadingFileURLsOnly: true]) as? [URL], items.count == 1 else {return nil}
        return items.first
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        highlighted = file(sender) != nil
        return highlighted ? .copy : []
    }
    override func draggingExited(_ sender: NSDraggingInfo?) { highlighted = false }
    override func draggingEnded(_ sender: NSDraggingInfo) { highlighted = false }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        highlighted = false
        guard let url = file(sender) else { return false }
        onFile?(url)
        return true
    }
    override func draw(_ dirtyRect: NSRect) {
        VoiceInk.paper.setFill()
        dirtyRect.fill()
        if highlighted {
            VoiceInk.accent.setStroke()
            let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 6, dy: 6), xRadius: 12, yRadius: 12)
            path.lineWidth = 2
            path.stroke()
        }
    }
}

// The control doubles as a play/stop button and a waveform of the exact
// samples the pet will play. No microphone or system volume access.
private final class WaveButton: VoiceButton {
    var progress: Double? { didSet { needsDisplay = true } }
    private var bars = [CGFloat]()
    private var seconds = 0.0
    private var placeholder = ""
    private var hovered = false { didSet { needsDisplay = true } }
    private var area: NSTrackingArea?

    override var focusRingMaskBounds: NSRect { bounds.insetBy(dx: 1, dy: 1) }
    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: focusRingMaskBounds, xRadius: 15, yRadius: 15).fill()
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let tracking = NSTrackingArea(rect: .zero, options: [.activeInKeyWindow, .mouseEnteredAndExited, .inVisibleRect], owner: self)
        addTrackingArea(tracking)
        area = tracking
    }
    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }
    override func resetCursorRects() { if isEnabled { addCursorRect(bounds, cursor: .pointingHand) } }
    func load(_ data: Data?, busy: Bool) {
        bars = []
        // Library clips were already validated. Personalized stock voices
        // have a different sample rate from imported recordings.
        seconds = data.map(VoiceTake.duration(of:)) ?? 0
        isEnabled = !busy && seconds > 0
        window?.invalidateCursorRects(for: self)
        needsDisplay = true
        guard isEnabled, let data else {
            placeholder = busy ? "正在选取叫声片段…" : "暂无可试听的叫声"
            setAccessibilityLabel(placeholder)
            setAccessibilityValue(nil)
            setAccessibilityHelp(nil)
            toolTip = nil
            return
        }
        setAccessibilityLabel(title)
        toolTip = "点按波形或按空格键试听，再按一次停止"
        setAccessibilityHelp(toolTip)
        data.withUnsafeBytes { bytes in
            let samples = (data.count-44)/2
            let count = 66
            for i in 0..<count {
                var peak = 0
                for j in i*samples/count..<(i+1)*samples/count {
                    let x = bytes.loadUnaligned(fromByteOffset: 44+2*j, as: Int16.self)
                    peak = max(peak,abs(Int(Int16(littleEndian: x))))
                }
                bars.append(CGFloat(peak))
            }
        }
        let peak = max(1,bars.max() ?? 1)
        bars = bars.map { max(3, 45*sqrt($0/peak)) }
        setAccessibilityValue(String(format: "%.2f 秒",seconds))
    }
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: focusRingMaskBounds, xRadius: 15, yRadius: 15)
        VoiceInk.tint.setFill()
        path.fill()
        if NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast || (isEnabled && hovered && window?.isKeyWindow == true) {
            VoiceInk.accent.setStroke()
            path.lineWidth = 1.5
            path.stroke()
        }
        let y = bounds.midY
        guard isEnabled else {
            let label = placeholder as NSString
            let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 14, weight: .medium), .foregroundColor: VoiceInk.hint]
            let size = label.size(withAttributes: attributes)
            label.draw(at: NSPoint(x: round(bounds.midX-size.width/2), y: round(y-size.height/2)), withAttributes: attributes)
            return
        }
        let orange = isHighlighted ? VoiceInk.pressed : VoiceInk.accent
        orange.setFill()
        NSBezierPath(ovalIn: NSRect(x: 15, y: y-20, width: 40, height: 40)).fill()
        VoiceInk.onPrimary.setFill()
        if progress != nil {
            NSBezierPath(roundedRect: NSRect(x:29,y:y-6,width:12,height:12),xRadius:2,yRadius:2).fill()
        } else {
            let triangle = NSBezierPath()
            triangle.move(to: NSPoint(x:30,y:y-8))
            triangle.line(to: NSPoint(x:42,y:y))
            triangle.line(to: NSPoint(x:30,y:y+8))
            triangle.close()
            triangle.fill()
        }
        let interval = (bounds.width - 155) / CGFloat(max(1, bars.count-1))
        for (i,height) in bars.enumerated() {
            let x = 72 + CGFloat(i)*interval
            let active = progress.map { Double(i)/Double(bars.count) <= $0 } ?? true
            orange.withAlphaComponent(active ? 1 : 0.31).setFill()
            NSBezierPath(roundedRect:NSRect(x:x,y:y-height/2,width:2.8,height:height),xRadius:1.4,yRadius:1.4).fill()
        }
        let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        let text = String(format: "%.2f 秒", seconds) as NSString
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: VoiceInk.text]
        let size = text.size(withAttributes: attrs)
        text.draw(at:NSPoint(x:bounds.width-size.width-17,y:round(y-size.height/2)),withAttributes:attrs)
    }
}

final class VoicePanel: NSObject, NSWindowDelegate {
    private let library: VoiceLibrary
    private let window: VoiceWindow
    private let surface: VoiceSurface
    private let picker = VoiceChoice()
    private let subject = NSTextField(labelWithString: "")
    private let wave = WaveButton()
    private let status = NSTextField(labelWithString: "")
    private let hint = NSTextField(wrappingLabelWithString: "")
    private let spinner = NSProgressIndicator()
    private let choose = VoiceButton()
    private let restore = VoiceButton()
    private let cancel = VoiceButton()
    private let apply = VoiceApply()
    private let segments = VoiceSegments()
    private var pets = [VoicePet]()
    private var pet: VoicePet? {
        let index = picker.indexOfSelectedItem
        return pets.indices.contains(index) ? pets[index] : nil
    }
    private var takes = [VoiceTake]()
    private var take: VoiceTake? {
        let index = segments.selectedSegment
        return takes.indices.contains(index) ? takes[index] : nil
    }
    private var restoring = false
    private var job: UUID?
    private var clock: Timer?
    private weak var preview: VoicePlayback?
    private var pending: Bool { restoring || !takes.isEmpty }
    private var clip: Data? {
        guard let pet else { return nil }
        if restoring { return library.original(pet) }
        return takes.isEmpty ? library.sound(pet) : take?.data
    }
    var isOpen: Bool { window.isVisible || window.isMiniaturized }
    var editing: Bool { window.isKeyWindow || window.attachedSheet != nil || clock != nil }

    init(library: VoiceLibrary) {
        self.library = library
        let rect = NSRect(x:0, y:0, width:538, height:220)
        window = VoiceWindow(contentRect: rect, styleMask: [.titled,.closable], backing: .buffered, defer: false)
        surface = VoiceSurface(frame: rect)
        super.init()
        window.title = "宠物叫声"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.backgroundColor = VoiceInk.paper
        window.contentView = surface
        window.escape = { [weak self] in
            guard let self else { return }
            if self.clock != nil { self.stop() }
            else if self.job != nil || self.pending { self.discard() }
            else { self.window.performClose(nil) }
        }
        window.center()
        surface.registerForDraggedTypes([.fileURL])
        surface.onFile = { [weak self] url in self?.load(url) }
        func add(_ control: NSControl, _ rect: NSRect, _ action: Selector? = nil) {
            control.frame = rect
            control.target = self
            control.action = action
            surface.addSubview(control)
        }
        func button(_ b: NSButton, _ title: String, _ rect: NSRect, _ action: Selector) {
            b.title = title
            b.bezelStyle = .rounded
            b.controlSize = .large
            b.font = .systemFont(ofSize: 13, weight: .medium)
            add(b, rect, action)
        }
        picker.controlSize = .large
        picker.font = .systemFont(ofSize: 14,weight:.semibold)
        picker.cell?.lineBreakMode = .byTruncatingTail
        picker.setAccessibilityLabel("选择宠物")
        add(picker, NSRect(x:19,y:11,width:293,height:36), #selector(changePet))
        subject.font = .systemFont(ofSize: 16,weight:.semibold)
        subject.textColor = VoiceInk.text
        subject.lineBreakMode = .byTruncatingTail
        add(subject, NSRect(x:22,y:17,width:371,height:24))
        status.font = .systemFont(ofSize: 13,weight:.medium)
        status.textColor = VoiceInk.hint
        status.lineBreakMode = .byTruncatingTail
        add(status, NSRect(x:318,y:20,width:77,height:22))
        button(choose, "导入声音…", NSRect(x:398,y:11,width:121,height:36), #selector(browse))
        choose.image = NSImage(systemSymbolName:"square.and.arrow.down",accessibilityDescription:nil)
        choose.imagePosition = .imageLeading
        wave.title = "试听叫声"
        wave.isBordered = false
        wave.focusRingType = .exterior
        add(wave, NSRect(x:23,y:61,width:492,height:88), #selector(listen))
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        spinner.frame = NSRect(x:176,y:97,width:16,height:16)
        spinner.setAccessibilityLabel("正在处理录音")
        surface.addSubview(spinner)
        hint.font = .systemFont(ofSize:13)
        hint.maximumNumberOfLines = 2
        hint.lineBreakMode = .byWordWrapping
        add(hint, NSRect(x:24,y:161,width:490,height:44))
        segments.trackingMode = .selectOne
        segments.segmentDistribution = .fillEqually
        segments.setAccessibilityLabel("选取叫声片段")
        add(segments, NSRect(x:21,y:210,width:237,height:31), #selector(selectTake))
        button(restore, "恢复默认", NSRect(x:404,y:207,width:115,height:36), #selector(tryDefault))
        button(cancel, "取消", NSRect(x:300,y:207,width:89,height:36), #selector(discard))
        button(apply, "使用这段", NSRect(x:399,y:207,width:120,height:36), #selector(save))
        apply.isBordered = false
        apply.focusRingType = .exterior
        window.autorecalculatesKeyViewLoop = false
        window.initialFirstResponder = wave
    }

    func show(_ items: [VoicePet], selected: VoicePet) {
        guard !items.isEmpty else { return }
        // Keep an open file chooser or unsaved clip bound to its original pet.
        if !pending && job == nil && window.attachedSheet == nil {
            stop()
            pets = items
            let byName = Dictionary(grouping: items, by: \.name)
            picker.removeAllItems()
            for item in items {
                var label = item.name
                if let group = byName[item.name], group.count > 1, let i = group.firstIndex(of: item) {
                    label += "（\(i+1)）"
                }
                let option = NSMenuItem(title:label,action:nil,keyEquivalent:"")
                option.toolTip = label
                option.image = NSImage(systemSymbolName:["dog","bai","woof"].contains(item.preset)
                    ? "dog.fill" : "cat.fill", accessibilityDescription:nil)
                picker.menu?.addItem(option)
            }
            picker.selectItem(at: items.firstIndex { $0.id == selected.id } ?? 0)
            refresh()
        }
        window.makeKeyAndOrderFront(nil)
        if #available(macOS 14, *) { NSApp.activate() }
        else { NSApp.activate(ignoringOtherApps:true) }
    }

    @objc private func browse() {
        guard let pet, window.attachedSheet == nil, job == nil, !pending else { return }
        stop()
        let panel = NSOpenPanel()
        panel.message = "为「" + pet.name + "」选择一段录音，最长 2 分钟"
        panel.prompt = "导入录音"
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        surface.acceptsDrop = false
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, self.pet?.id == pet.id else { return }
            self.surface.acceptsDrop = true
            if response == .OK, let url = panel.url { self.load(url) }
        }
    }

    func load(_ url: URL) {
        guard pet != nil, !pending, job == nil else { return }
        let id = UUID()
        job = id
        refresh()
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            let result = Result { try VoiceImport.read(url) }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.job == id else { return }
                self.job = nil
                do {
                    let clips = try result.get()
                    guard !clips.isEmpty else { throw VoiceImport.silence }
                    self.takes = clips
                    self.segments.segmentCount = clips.count
                    for i in self.takes.indices {
                        self.segments.setLabel(i == 0 ? "推荐" : "片段 \(i+1)", forSegment:i)
                    }
                    self.segments.selectedSegment = 0
                    self.refresh()
                } catch { self.refresh(error.localizedDescription, error:true) }
            }
        }
    }

    @objc private func changePet() { refresh() }
    @objc private func selectTake() { refresh() }
    @objc private func tryDefault() { restoring = true; refresh() }
    @objc private func discard() { job = nil; takes = []; restoring = false; refresh() }
    @objc private func save() {
        guard let pet, pending, job == nil, apply.isEnabled else { return }
        do {
            let wasDefault = restoring
            if restoring { try library.restore(pet) }
            else if let data = clip { try library.save(data, for:pet) }
            else { return }
            takes = []
            restoring = false
            refresh(wasDefault ? "已恢复默认叫声。点按波形试听。" : "已为「" + pet.name + "」保存叫声。点按波形试听。")
        } catch { refresh(error.localizedDescription,error:true) }
    }

    private func refresh(_ message: String? = nil, error: Bool = false) {
        stop()
        guard let pet else { return }
        let busy = job != nil
        let custom = library.recording(pet) != nil
        // Keep the top controls stationary when the confirmation row appears.
        let height: CGFloat = pending || custom || busy ? 262 : 220
        if surface.bounds.height != height {
            var frame = window.frame
            let delta = height - surface.bounds.height
            frame.origin.y -= delta
            frame.size.height += delta
            if let screen = window.screen { frame.origin.y = max(screen.visibleFrame.minY, frame.minY) }
            window.setFrame(frame, display:true)
        }
        wave.load(busy ? nil : clip, busy: busy)
        if busy { spinner.startAnimation(nil) }
        else { spinner.stopAnimation(nil) }
        picker.toolTip = picker.titleOfSelectedItem
        picker.font = .systemFont(ofSize: (picker.titleOfSelectedItem?.count ?? 0) > 14 ? 13 : 14, weight:.semibold)
        picker.isEnabled = !pending && !busy
        picker.isHidden = !picker.isEnabled
        subject.isHidden = picker.isEnabled
        subject.stringValue = picker.titleOfSelectedItem ?? pet.name
        subject.toolTip = subject.stringValue
        status.frame.origin.x = picker.isEnabled ? 318 : 439
        status.alignment = picker.isEnabled ? .left : .right
        choose.isHidden = pending || busy
        surface.acceptsDrop = !pending && !busy
        segments.isHidden = takes.count < 2
        cancel.frame.origin.x = busy ? 430 : 300
        cancel.isHidden = !pending && !busy
        cancel.toolTip = busy ? "取消本次导入" : "放弃本次更改，保留原来的叫声"
        apply.isHidden = !pending
        apply.isEnabled = pending && wave.isEnabled
        // Require a deliberate action before removing a saved recording.
        apply.keyEquivalent = pending && !restoring ? "\r" : ""
        apply.title = restoring ? "恢复默认" : "使用这段"
        restore.isHidden = !custom || pending || busy
        status.textColor = pending ? VoiceInk.accent : VoiceInk.hint
        hint.textColor = error ? VoiceInk.warning : VoiceInk.hint
        if busy {
            status.stringValue = "导入中"
            hint.stringValue = "正在本机降噪并调整音量。\n取消导入会保留原来的叫声。"
        } else if !wave.isEnabled {
            status.stringValue = "叫声缺失"
            hint.textColor = VoiceInk.warning
            hint.stringValue = restoring ? "默认叫声暂时无法读取。已保留当前录音，请取消后重试。" : "请导入一段录音，为这只宠物设置叫声。"
        } else if restoring {
            status.stringValue = "待恢复"
            hint.stringValue = "点按波形试听默认叫声。\n确认恢复后，将移除这只宠物的自定义录音。"
        } else if let take {
            status.stringValue = "待确认"
            hint.stringValue = String(format:"选自原录音 %.2f – %.2f 秒，已降噪并调整音量。\n点按波形试听，确认后保存到这只宠物。",
                                      take.start, take.start+take.duration)
        } else {
            status.stringValue = custom ? "自定义叫声" : "默认叫声"
            hint.stringValue = "点按波形试听，或拖入一段最长 2 分钟的录音。支持 WAV、MP3、M4A 等。\n选段、降噪和音量调整都在本机完成。"
        }
        if let message { hint.stringValue = message }
        hint.toolTip = hint.stringValue
        let controls: [NSControl] = [picker, choose, wave, segments, restore, cancel, apply]
        let enabled = controls.filter { !$0.isHidden && $0.isEnabled }
        for (i, element) in enabled.enumerated() { element.nextKeyView = enabled[(i+1) % enabled.count] }
        if let control = window.firstResponder as? NSControl, !enabled.contains(control) {
            window.makeFirstResponder(wave.isEnabled ? wave : enabled.first)
        }
        if window.isVisible, message != nil || busy || pending {
            let announcement = message ?? (busy ? "正在处理录音" : hint.stringValue)
            NSAccessibility.post(element:window, notification:.announcementRequested,
                userInfo:[.announcement:announcement, .priority:NSAccessibilityPriorityLevel.medium.rawValue])
        }
    }

    @objc private func listen() {
        if clock != nil { stop(); return }
        guard wave.isEnabled, job == nil else { return }
        refresh()
        let failure: () -> Void = { [weak self] in
            guard let self, self.preview === self.library.player else { return }
            self.refresh("音频输出无响应，请检查系统输出设备后再试听。", error:true)
        }
        guard library.play(clip, failed:failure), let current = library.player else { failure(); return }
        preview = current
        wave.title = "停止试听"
        wave.setAccessibilityLabel(wave.title)
        wave.progress = 0
        let timer = Timer(timeInterval:1.0/30, repeats:true) { [weak self] _ in
            guard let self else { return }
            guard self.library.player === current, current.isPlaying else {
                self.clearProgress()
                return
            }
            self.wave.progress = current.progress
        }
        clock = timer
        RunLoop.main.add(timer, forMode:.common)
    }
    private func stop() {
        // The desktop and studio use this same library. Only stop our preview.
        if let preview, library.player === preview { library.stop() }
        clearProgress()
    }
    private func clearProgress() {
        clock?.invalidate()
        clock = nil
        preview = nil
        wave.progress = nil
        wave.title = "试听叫声"
        wave.setAccessibilityLabel(wave.title)
    }
    func windowWillClose(_ notification: Notification) {
        stop()
        spinner.stopAnimation(nil)
        job = nil
        takes = []
        restoring = false
    }
}
