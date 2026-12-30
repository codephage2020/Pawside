import AppKit
import QuartzCore
import SwiftUI

final class PawOverlayPanel: NSPanel {
    var allowKeyFocus: Bool = false
    var onEscape: (() -> Void)?
    var onKey: ((NSEvent) -> Bool)?

    override var canBecomeKey: Bool { allowKeyFocus }
    override var canBecomeMain: Bool { false }

    /// Candidate confirmation and cancellation belong to the text input
    /// client. Some IMEs clear the marked range during the same key event.
    private var beganWithMarkedText = false
    private(set) var dispatchedEvent: NSEvent?
    private(set) var modifiedClick = false
    var isComposing: Bool {
        beganWithMarkedText || (firstResponder as? NSTextView)?.hasMarkedText() == true
    }

    override func sendEvent(_ event: NSEvent) {
        let previous = beganWithMarkedText
        let previousEvent = dispatchedEvent
        dispatchedEvent = event
        if event.type == .keyDown { beganWithMarkedText = isComposing }
        if event.type == .leftMouseDown {
            modifiedClick = isComposing || !event.modifierFlags.intersection([.option, .command, .control, .shift]).isEmpty
        }
        defer {
            beganWithMarkedText = previous
            dispatchedEvent = previousEvent
            if event.type == .leftMouseUp { modifiedClick = false }
        }
        super.sendEvent(event)
    }

    override func cancelOperation(_ sender: Any?) {
        if !isComposing { onEscape?() }
    }

    // A menu-bar application has no Edit menu. Route editing commands to
    // this panel's active field only, leaving the IME in charge of marked text.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if allowKeyFocus, !isComposing, let editor = firstResponder as? NSTextView {
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            let key = event.charactersIgnoringModifiers?.lowercased()
            if flags == .command {
                switch key {
                case "a": editor.selectAll(nil)
                case "c": editor.copy(nil)
                case "x": editor.cut(nil)
                case "v": editor.paste(nil)
                case "z": editor.undoManager?.undo()
                default: return super.performKeyEquivalent(with: event)
                }
                return true
            }
            if flags == [.command, .shift], key == "z" {
                editor.undoManager?.redo()
                return true
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if onKey?(event) == true { return }
        if event.keyCode == 53 && !isComposing {
            onEscape?()
            return
        }
        super.keyDown(with: event)
    }
}

// MARK: - Embodied Pet Overlay Controller

@MainActor
final class PawPetOverlayController {
    private static let defaultLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.cursorWindow)) - 1)

    var onResolveAsk: ((String, String?, String?, String?) -> Bool)?
    var onDismissAsk: ((String) -> Void)?
    var onPickIME: ((String, PawAskAction) -> Void)?
    var onDismissIME: (() -> Void)?
    var onDismissPluginStatus: ((PawAgentStatus) -> Void)?
    var onSubmitQuickCommand: ((String) -> Bool)?
    var onComposeCommand: ((String) -> Void)?
    var onUnsentTaskDraft: ((String, String) -> Void)?
    var desktopTaskURL: ((String) -> URL?)? {
        get { model.desktopTaskURL }
        set { model.desktopTaskURL = newValue }
    }
    var localTaskName: ((String) -> String?)? {
        get { model.localTaskName }
        set { model.localTaskName = newValue }
    }

    private let model = PawOverlayModel()
    private let hostingView: NSHostingView<PawOverlayContentView>
    private let panel: PawOverlayPanel

    private var needsRemeasure: Bool = true
    private var measuredPanelSize: CGSize = .zero
    private var reportedPanelSize: CGSize = .zero
    private var currentVisualOrigin: CGPoint?
    private var fittedCrown: CGPoint?
    private var lastAnchorTime: CFTimeInterval?
    private var hasSnappedForCurrentVisibility: Bool = false
    private var pinnedAnchor: Anchor?
    private var replyHold: ReplyHold?
    private var composingReceiverID: String?
    private var presentedScreen: CGRect?
    private var compactHeight: CGFloat?
    private var recipient: String?
    private var recipientDeadline: Date?
    private var hiddenInvitations = Set<String>()
    private var desktopTasks: [PawCommandReceiver] { model.desktopTasks }
    private var desktopDrafts: [String: String] = [:]
    private var requestCommandFocus = false
    private var lastChoiceTime = -Double.infinity
    private var allowsReplies = true
    private var receiptExpiry: DispatchWorkItem?

    private struct Anchor {
        let point: CGPoint
        let scale: CGFloat
        let screen: CGRect
        var cursorGuard: CGRect?
    }

    /// Hold only the pet's position across a brief agent round trip. The
    /// receipt and progress remain passive, including their transparent edges.
    private struct ReplyHold {
        let source: String
        let taskID: String
        var until: CFTimeInterval
    }

    private static let minContentWidth: CGFloat = PawOverlayLayoutMetrics.shadowHorizontalPad * 2 + 24
    private static let minContentHeight: CGFloat = PawOverlayLayoutMetrics.shadowTopPad + PawOverlayLayoutMetrics.shadowBottomPad + 20

    init() {
        let rootView = PawOverlayContentView(model: model)
        hostingView = NSHostingView(rootView: rootView)
        hostingView.sizingOptions = [.intrinsicContentSize]
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor

        panel = PawOverlayPanel(
            contentRect: NSRect(x: 0, y: 0, width: 220, height: 80),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.contentView = hostingView
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = true
        panel.level = Self.defaultLevel
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        panel.onEscape = { [weak self] in
            self?.handleEscape()
        }

        wireModelCallbacks()
    }

    var usesThoughtCloud: Bool {
        model.showsTaskCard || model.showsFinishedThought || model.showsInputThought ||
            (model.mode == .quickCommand && model.commandTaskID != nil)
    }

    var isInteractiveVisible: Bool {
        panel.isVisible && model.isInteractive
    }

    var isHoldingPosition: Bool {
        panel.isVisible && ((model.isInteractive && (!model.showsTaskCard || pinnedAnchor != nil)) || hasReplyHold)
    }

    private var hasReplyHold: Bool {
        guard pinnedAnchor != nil, let hold = replyHold, hold.until > CACurrentMediaTime(),
              let status = model.primaryStatus, status.id == hold.taskID,
              status.expiresAt.map({ $0 > Date() }) ?? true else { return false }
        return status.state == .working || status.state == .waiting || status.state == .thinking
    }

    private func beginReplyHold(source: String) {
        guard allowsReplies, pinnedAnchor != nil, panel.isVisible,
              let task = model.activeStatuses.singleTask(for: source) else { return }
        replyHold = ReplyHold(source: source, taskID: task.id, until: CACurrentMediaTime() + 6)
    }

    private func continueReplyHold() -> Bool {
        guard allowsReplies, hasReplyHold, let hold = replyHold,
              model.activeStatuses.singleTask(for: hold.source)?.id == hold.taskID else { return false }
        switch model.mode {
        case .status, .receipt:
            return true
        case .bubble(let item):
            return item.anchor == .pet && item.progress != nil &&
                item.source.localizedCaseInsensitiveCompare(hold.source) == .orderedSame
        case .listen(let receivers):
            guard receivers.first?.source.localizedCaseInsensitiveCompare(hold.source) == .orderedSame
            else { return false }
            // A new button must not appear under the mouse after a passive
            // card. Keep the same pet, but recheck the pointer and IME.
            pinnedAnchor?.cursorGuard = pointerGuard
            replyHold = nil
            return true
        default:
            return false
        }
    }

    var isInteractive: Bool { model.isInteractive }
    var isEditing: Bool { panel.isKeyWindow && model.needsKeyFocus }
    var commandIsOpen: Bool { model.quickCommandOpen }
    var visibleReceivers: [PawCommandReceiver] {
        guard case .listen(let visible) = model.mode else { return [] }
        return visible
    }
    var presentedReceivers: [PawCommandReceiver] {
        let visible = visibleReceivers
        guard visible.count > 1, visible.first?.isDesktopTask == true,
              let lead = model.leadingTask(in: visible) else { return visible }
        return [lead]
    }

    func contains(_ point: CGPoint) -> Bool {
        guard isInteractiveVisible, panel.frame.contains(point) else { return false }
        guard model.showsTaskCard else { return true }
        let local = CGPoint(x: point.x - panel.frame.minX, y: panel.frame.maxY - point.y)
        return model.taskButtons.contains { id, frame in
            guard frame.contains(local) else { return false }
            guard !model.tasksExpanded else { return true }
            if id == "disclosure" {
                let side: CGFloat = model.tailOffset > 0 ? -1 : 1
                return PawThoughtTarget(badgeSide: model.receivers.isEmpty && model.appUpdates.count > 1 ? side : 0)
                    .path(in: frame).contains(local)
            }
            return Path(ellipseIn: frame).contains(local)
        }
    }

    // Marked text may still be held by the IME and absent from the binding.
    private var editorHasText: Bool {
        panel.isComposing || (panel.firstResponder as? NSTextView)?.string.isEmpty == false
    }

    func setCommandRecipient(_ name: String?, expiresAt: Date? = nil) {
        recipient = name
        recipientDeadline = expiresAt
        // A draft belongs to the receiver that was shown at the time of
        // opening, even if another agent connects before the user sends it.
        if commandIsOpen && model.commandRecipient != name && !model.commandUnavailable {
            if model.quickCommandText.isEmpty && !editorHasText {
                closeQuickCommand()
                return
            }
            model.commandUnavailable = true
            needsRemeasure = true
        }
    }

    func sync(
        bubble: PawBubbleItem?,
        statuses: [PawAgentStatus],
        ask: PawAskRequest?,
        imeHint: PawIMEHint?,
        receivers: [PawCommandReceiver] = [],
        allowsReplies: Bool = true,
        allowsCodexTasks: Bool = true,
        quiet: Bool = false,
        askOutcome: (String) -> String? = { _ in nil }
    ) {
        let previousMode = model.mode
        // Focus and hiding only suspend the UI. Keep matching the live task
        // IDs while quiet so an ending task returns its draft exactly once.
        let keepTasks = allowsReplies && allowsCodexTasks
        self.allowsReplies = allowsReplies && !quiet
        // The input method may still own the last syllable. Preserve only
        // this panel's active editor as plain draft text before it resigns.
        if allowsReplies, isEditing, let editor = panel.firstResponder as? NSTextView,
           editor.hasMarkedText() {
            switch previousMode {
            case .quickCommand where keepTasks && !requestCommandFocus:
                if let id = model.commandTaskID, quiet || !receivers.contains(where: { $0.id == id }) {
                    model.quickCommandText = editor.string
                }
            case .ask(let question) where (quiet || ask != question) && (allowsCodexTasks || question.desktopTask != true):
                model.askReplyText = editor.string
            default: break
            }
        }
        if model.quiet != quiet { model.quiet = quiet }
        if quiet && model.editingAsk { model.editingAsk = false }
        if !self.allowsReplies || (!keepTasks && model.commandTaskID != nil) {
            replyHold = nil
            recipient = nil
            recipientDeadline = nil
            closeQuickCommand(keepingDraft: keepTasks)
        }
        if !keepTasks { desktopDrafts.removeAll() }
        let ask = allowsReplies && (allowsCodexTasks || ask?.desktopTask != true) ? ask : nil
        if case .ask(let previous) = previousMode, previous != ask,
           askOutcome(previous.id) == "answered" {
            beginReplyHold(source: previous.source)
        }
        let active = allowsReplies ? receivers.filter {
            $0.expiresAt > Date() && (allowsCodexTasks || !$0.isDesktopTask)
        } : []
        let previousTasks = desktopTasks
        let nextTasks = active.filter(\.isDesktopTask)
        if previousTasks != nextTasks { model.desktopTasks = nextTasks }
        if let id = model.failedTaskLink, !desktopTasks.contains(where: { $0.id == id }) {
            model.failedTaskLink = nil
        }
        // A late title, model switch or delivery upgrade changes presentation
        // only. Drafts and routing stay bound to this exact turn and source.
        func isLive(_ task: PawCommandReceiver) -> Bool {
            desktopTasks.contains { $0.id == task.id && $0.source == task.source }
        }
        if model.tasksExpanded {
            let keepsDesktop = self.allowsReplies && previousTasks.contains(where: isLive)
            let keepsPlugin = !quiet && model.activeStatuses.contains { old in
                old.pluginID != nil && statuses.contains { $0.pluginID == old.pluginID && $0.id == old.id }
            }
            if !keepsDesktop && !keepsPlugin { model.tasksExpanded = false }
        }
        for task in previousTasks where !isLive(task) {
            guard let text = desktopDrafts.removeValue(forKey: task.id),
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            onUnsentTaskDraft?(task.source, text)
        }
        if let id = model.commandTaskID {
            if let task = desktopTasks.first(where: { $0.id == id && $0.source == model.commandRecipient }) {
                if model.commandTask != task { model.commandTask = task }
            } else {
                setCommandRecipient(nil)
            }
        }
        hiddenInvitations.formIntersection(active.map(\.id))
        let offers = active.filter { !hiddenInvitations.contains($0.id) }
        if !self.allowsReplies || ask != nil || imeHint != nil || offers.contains(where: { !$0.isDesktopTask }) ||
            model.activeBubble != bubble || model.activeStatuses != statuses {
            clearReceipt()
        }
        if model.receivers != offers { model.receivers = offers }
        if model.activeBubble != bubble {
            model.activeBubble = bubble
        }
        if model.activeStatuses != statuses {
            model.activeStatuses = statuses
            if model.showsTaskCard { needsRemeasure = true }
        }
        let clearReply = !allowsReplies || (!allowsCodexTasks && model.displayedAsk?.desktopTask == true)
        if model.pendingAsk != ask || (clearReply && model.heldAsk != nil) {
            if clearReply {
                model.heldAsk = nil
            } else if model.heldAsk == nil, let previous = model.pendingAsk, previous.allowInput,
                      !model.askReplyText.isEmpty || (model.editingAsk && editorHasText),
                      let outcome = askOutcome(previous.id), outcome == "timeout" || outcome == "cancelled" {
                model.heldAsk = previous
            }
            if model.heldAsk == nil {
                model.editingAsk = false
                model.askReplyText = ""
            }
            model.pendingAsk = ask
            needsRemeasure = true
        }
        if model.activeIMEHint != imeHint {
            model.activeIMEHint = imeHint
        }

        if previousMode != model.mode {
            needsRemeasure = true
            if model.isInteractive || pinnedAnchor != nil {
                // Preserve the anchor when a title or receipt arrives.
                let sameTask: Bool
                if case .listen(let previous) = previousMode, model.showsTaskCard,
                   let lead = previous.first, let next = offers.first {
                    sameTask = lead.id == next.id && lead.source == next.source
                } else {
                    sameTask = false
                }
                if !sameTask && !continueReplyHold() { releaseAnchor() }
            } else if case .bubble(let previous) = previousMode, case .bubble(let next) = model.mode,
                      previous.anchor != next.anchor {
                releaseAnchor()
            }
            updatePanelInteractionState()
            if model.mode == .none {
                hidePanel()
            } else if previousMode == .none || model.isInteractive {
                hasSnappedForCurrentVisibility = false
            }
        }
    }

    func toggleQuickCommand(receiverID: String? = nil) {
        if model.quickCommandOpen {
            closeQuickCommand()
        } else {
            guard allowsReplies else { return }
            clearReceipt()
            // The first offer owns the current anchor. Choosing another
            // recipient must place its editor beside that task's own pet.
            if case .listen(let current) = model.mode, let lead = current.first,
               lead.source == recipient, lead.expiresAt == recipientDeadline,
               receiverID == nil || lead.id == receiverID {
                composingReceiverID = lead.id
            }
            if composingReceiverID == nil { releaseAnchor() }
            requestCommandFocus = true
            model.editingAsk = false
            model.commandSession &+= 1
            model.commandRecipient = recipient
            model.commandDeadline = recipientDeadline
            model.commandTask = desktopTasks.first {
                $0.id == (receiverID ?? composingReceiverID) && $0.source == recipient
            }
            model.quickCommandText = model.commandTaskID.flatMap { desktopDrafts.removeValue(forKey: $0) } ?? ""
            model.queueFailed = false
            model.commandUnavailable = recipient == nil
            model.quickCommandOpen = true
            needsRemeasure = true
            updatePanelInteractionState()
        }
    }

    func closeQuickCommand(keepingDraft: Bool = true) {
        guard model.quickCommandOpen else { return }
        if keepingDraft, let id = model.commandTaskID,
           !model.quickCommandText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if !model.commandUnavailable, desktopTasks.contains(where: { $0.id == id }) {
                desktopDrafts[id] = model.quickCommandText
            } else if let source = model.commandRecipient {
                onUnsentTaskDraft?(source, model.quickCommandText)
            }
        }
        requestCommandFocus = false
        model.quickCommandOpen = false
        model.quickCommandText = ""
        model.commandTask = nil
        model.queueFailed = false
        model.commandRecipient = nil
        model.commandDeadline = nil
        let returningToInvitation: Bool
        if case .listen(let current) = model.mode {
            returningToInvitation = current.first?.id == composingReceiverID
        } else {
            returningToInvitation = false
        }
        composingReceiverID = nil
        if !returningToInvitation && !continueReplyHold() { releaseAnchor() }
        needsRemeasure = true
        updatePanelInteractionState()
        if model.mode == .none {
            hidePanel()
        }
    }

    func updateAnchor(
        petPoint: CGPoint,
        petScale: Double,
        screen: CGRect,
        avoidRects: [CGRect],
        isTyping: Bool,
        hidden: Bool,
        caretRect: CGRect? = nil,
        crownOffset: CGPoint? = nil
    ) {
        let shouldShow = !hidden && model.mode != .none
        guard shouldShow else {
            hidePanel()
            return
        }

        // Keep candidate windows above the card, including in our own fields
        // and when input-source hints are enabled without key-count tracking.
        let underCandidates = isTyping || model.needsKeyFocus || model.activeIMEHint != nil
        let targetLevel: NSWindow.Level = underCandidates ? .normal : Self.defaultLevel
        if panel.level != targetLevel {
            panel.level = targetLevel
        }

        let thought = usesThoughtCloud
        if !thought {
            fittedCrown = nil
        } else if pinnedAnchor == nil || fittedCrown == nil {
            // Stabilize the small breathing / blink differences in the atlas.
            // Movement of the pet itself remains synchronous with its sprite.
            let raw = crownOffset ?? CGPoint(x: 0, y: 55)
            let target = CGPoint(x: raw.x * petScale, y: max(3, raw.y * petScale) + 2)
            if let old = fittedCrown, presentedScreen == screen, let lastAnchorTime,
               !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                let amount = 1 - exp(-min(0.1, CACurrentMediaTime() - lastAnchorTime) * 24)
                if hypot(old.x - target.x, old.y - target.y) > 1.1 {
                    fittedCrown = CGPoint(x: old.x + (target.x - old.x) * amount,
                                          y: old.y + (target.y - old.y) * amount)
                }
            } else {
                fittedCrown = target
            }
        }
        let anchor = anchor(for: petPoint, scale: petScale, screen: screen, caret: caretRect)
        let crown = fittedCrown.map { CGPoint(x: anchor.point.x + $0.x, y: anchor.point.y + $0.y) }
        let width = min(316, max(200, floor(anchor.screen.width - 32)))
        let height = min(compactHeight ?? 420, max(160, floor(anchor.screen.height - 48)))
        if model.cardWidth != width || model.cardHeight != height {
            model.cardWidth = width
            model.cardHeight = height
            needsRemeasure = true
        }
        remeasureFittingSize()
        guard hasValidMeasuredSize(measuredPanelSize) else {
            // Wait a frame for SwiftUI to commit the newly shown view before ordering front,
            // so we never flash a tiny empty clipped rectangle above the pet.
            hostingView.needsLayout = true
            hostingView.layoutSubtreeIfNeeded()
            return
        }

        let visualSize = CGSize(
            width: max(32, measuredPanelSize.width - PawOverlayLayoutMetrics.shadowHorizontalPad * 2),
            height: max(24, measuredPanelSize.height - PawOverlayLayoutMetrics.shadowTopPad - PawOverlayLayoutMetrics.shadowBottomPad)
        )

        var blocks = avoidRects
        if let caretRect { blocks.append(caretRect.insetBy(dx: -10, dy: -8)) }
        if let cursorGuard = anchor.cursorGuard { blocks.append(cursorGuard) }
        guard let placement = resolvePlacement(
            petPoint: anchor.point,
            petScale: anchor.scale,
            visualSize: visualSize,
            screen: anchor.screen,
            avoidRects: blocks,
            crown: crown
        ) else {
            // A document-wide editing line can split a small display in two.
            // Shorten the scrollable body first. If the IME occupies every
            // safe space, yield until it closes, keeping the reply in memory.
            if model.isInteractive, model.cardHeight > 160, visualSize.height > 175 {
                compactHeight = max(160, min(model.cardHeight - 48, floor(visualSize.height * 0.76)))
            }
            if panel.isVisible { panel.orderOut(nil) }
            return
        }

        if model.thoughtSideY != placement.sideY { model.thoughtSideY = placement.sideY }
        if model.tailDirection != placement.tailDirection {
            model.tailDirection = placement.tailDirection
        }

        let now = CACurrentMediaTime()
        let smoothedOrigin: CGPoint
        let travel = CGRect(origin: currentVisualOrigin ?? placement.visualOrigin, size: visualSize)
            .union(CGRect(origin: placement.visualOrigin, size: visualSize))
        let canGlide = hasSnappedForCurrentVisibility && pinnedAnchor == nil && !model.isInteractive && !thought &&
            presentedScreen == anchor.screen && anchor.screen.contains(travel) &&
            !blocks.contains(where: travel.intersects) &&
            !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if !canGlide || currentVisualOrigin == nil {
            smoothedOrigin = placement.visualOrigin
            hasSnappedForCurrentVisibility = true
        } else {
            let current = currentVisualOrigin!
            let dt = min(0.05, max(1.0 / 240.0, now - (lastAnchorTime ?? now)))
            let factor = CGFloat(1.0 - exp(-dt * 18.0))
            let dx = placement.visualOrigin.x - current.x
            let dy = placement.visualOrigin.y - current.y
            if hypot(dx, dy) < 0.25 {
                smoothedOrigin = placement.visualOrigin
            } else {
                smoothedOrigin = CGPoint(
                    x: current.x + dx * factor,
                    y: current.y + dy * factor
                )
            }
        }
        currentVisualOrigin = smoothedOrigin
        lastAnchorTime = now
        presentedScreen = anchor.screen

        // Keep speech tail pointing accurately at pet's head even when clamped or gliding.
        let maxTailOffset = max(0, visualSize.width / 2 - (thought ? 0 : 22))
        let rawTailOffset = (crown ?? anchor.point).x - (smoothedOrigin.x + visualSize.width / 2)
        let clampedTailOffset = min(max(rawTailOffset, -maxTailOffset), maxTailOffset)
        if abs(clampedTailOffset - model.tailOffset) > 0.5 {
            model.tailOffset = clampedTailOffset
        }

        let panelOrigin = CGPoint(
            x: round(smoothedOrigin.x - PawOverlayLayoutMetrics.shadowHorizontalPad),
            y: round(smoothedOrigin.y - PawOverlayLayoutMetrics.shadowBottomPad)
        )
        let targetFrame = NSRect(origin: panelOrigin, size: measuredPanelSize)
        if panel.frame.size != targetFrame.size {
            panel.setFrame(targetFrame, display: true)
            hostingView.needsLayout = true
            hostingView.layoutSubtreeIfNeeded()
            hostingView.needsDisplay = true
        } else if panel.frame.origin != targetFrame.origin {
            panel.setFrameOrigin(targetFrame.origin)
        }

        if !panel.isVisible {
            panel.orderFrontRegardless()
        }
        if model.showsTaskCard { updateTaskHitTesting(at: NSEvent.mouseLocation) }
        if requestCommandFocus && commandIsOpen {
            requestCommandFocus = false
            panel.makeKey()
        }
    }

    // MARK: - Private Helpers

    private var pointerGuard: CGRect {
        CGRect(origin: NSEvent.mouseLocation, size: .zero).insetBy(dx: -14, dy: -14)
    }

    private func anchor(for pet: CGPoint, scale: CGFloat, screen: CGRect, caret: CGRect?) -> Anchor {
        let pointer = NSEvent.mouseLocation
        if model.showsTaskCard, !model.tasksExpanded,
           !panel.isVisible || !panel.frame.insetBy(dx: -14, dy: -12).contains(pointer) {
            // Let the pet roam until the user approaches its controls.
            pinnedAnchor = nil
            replyHold = nil
            return Anchor(point: pet, scale: scale, screen: screen, cursorGuard: nil)
        }
        if let pinnedAnchor {
            if (model.isInteractive || hasReplyHold) && (pinnedAnchor.screen == screen ||
                NSScreen.screens.contains(where: { $0.visibleFrame == pinnedAnchor.screen })) {
                return pinnedAnchor
            }
            releaseAnchor()
        }
        if model.isInteractive {
            // Pin the *initial* position, including a small exclusion around
            // the cursor. Walking towards a button must not move it away.
            let fixed = Anchor(point: pet, scale: scale, screen: screen,
                               cursorGuard: model.showsTaskCard ? nil : pointerGuard)
            pinnedAnchor = fixed
            return fixed
        }
        if case .bubble(let bubble) = model.mode {
            let point: CGPoint
            switch bubble.anchor {
            case .cursor: point = pointer
            case .corner: point = CGPoint(x: screen.maxX - 35, y: screen.minY + 30)
            case .caret:
                guard let caret, !caret.isNull else { fallthrough }
                point = CGPoint(x: caret.midX, y: caret.midY)
            case .pet: return Anchor(point: pet, scale: scale, screen: screen, cursorGuard: nil)
            }
            let display = screen.contains(point) ? screen :
                NSScreen.screens.first(where: { $0.frame.contains(point) })?.visibleFrame ?? screen
            return Anchor(point: point, scale: 0.2, screen: display, cursorGuard: nil)
        }
        return Anchor(point: pet, scale: scale, screen: screen, cursorGuard: nil)
    }

    private func wireModelCallbacks() {
        model.canSubmit = { [weak self] in
            guard let self, self.isInteractiveVisible, !self.panel.isComposing, !self.panel.modifiedClick else { return false }
            guard let event = self.panel.dispatchedEvent ?? NSApp.currentEvent else { return true }
            switch event.type {
            case .leftMouseDown, .leftMouseUp:
                guard event.clickCount == 1,
                      event.timestamp - self.lastChoiceTime > 0.28 else { return false }
            case .keyDown:
                guard !event.isARepeat else { return false }
            default: return true
            }
            return event.modifierFlags.intersection([.option, .command, .control, .shift]).isEmpty
        }
        model.onBeginReply = { [weak self] in
            guard let self, self.isInteractiveVisible, self.model.displayedAsk?.allowInput == true,
                  !self.commandIsOpen, self.model.canSubmit?() == true else { return }
            self.model.editingAsk = true
            self.updatePanelInteractionState()
            self.panel.makeKey()
        }
        model.onResolveAsk = { [weak self] id, actionId, actionLabel, text in
            guard let self, self.allowsReplies, self.model.heldAsk == nil,
                  let ask = self.model.pendingAsk, ask.id == id else { return }
            self.lastChoiceTime = ProcessInfo.processInfo.systemUptime
            let background = self.model.ambientMode
            // The hub publishes its new state synchronously during delivery.
            self.beginReplyHold(source: ask.source)
            let recipient = self.model.askName
            if self.onResolveAsk?(id, actionId, actionLabel, text) == true {
                self.showReceipt(.init(state: .delivered, text: "已回复 \(recipient)"), over: background)
            } else {
                self.replyHold = nil
            }
        }
        model.onDismissAsk = { [weak self] id in
            guard let self, !self.panel.isComposing, self.model.displayedAsk?.id == id else { return }
            self.lastChoiceTime = ProcessInfo.processInfo.systemUptime
            if self.model.heldAsk == nil {
                self.onDismissAsk?(id)
            } else {
                // Closing a local draft must never dismiss the new queue head.
                if let held = self.model.heldAsk, held.desktopTask == true,
                   !self.model.askReplyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    self.onUnsentTaskDraft?(held.source, self.model.askReplyText)
                }
                self.model.askReplyText = ""
                self.model.editingAsk = false
                self.model.heldAsk = nil
                self.releaseAnchor()
                self.updatePanelInteractionState()
                if self.model.mode == .none { self.hidePanel() }
            }
        }
        model.onPickIME = { [weak self] hintId, action in
            guard let self else { return }
            self.lastChoiceTime = ProcessInfo.processInfo.systemUptime
            self.onPickIME?(hintId, action)
        }
        model.onDismissIME = { [weak self] in
            guard let self else { return }
            self.onDismissIME?()
        }
        model.onDismissPluginStatus = { [weak self] item in
            guard let self, item.pluginID != nil, self.model.activeStatuses.contains(item) else { return }
            self.onDismissPluginStatus?(item)
        }
        model.onComposeCommand = { [weak self] id in
            self?.onComposeCommand?(id)
        }
        model.onHideInvitations = { [weak self] in
            guard let self, case .listen(let visible) = self.model.mode else { return }
            if self.model.showsTaskCard { self.model.tasksExpanded = false }
            self.hiddenInvitations.formUnion(visible.map(\.id))
            self.model.receivers.removeAll { self.hiddenInvitations.contains($0.id) }
            self.releaseAnchor()
            self.updatePanelInteractionState()
            if self.model.mode == .none { self.hidePanel() }
        }
        model.onSubmitQuickCommand = { [weak self] text in
            guard let self, self.allowsReplies, self.commandIsOpen, !self.model.commandUnavailable,
                  let recipient = self.recipient, recipient == self.model.commandRecipient else { return }
            // Capture the destination before the hub publishes its updated
            // receiver list. Desktop tasks accept more than one supplement.
            let session = self.model.commandSession
            let taskID = self.model.commandTaskID
            let receipt = self.model.commandTask?.sendingReceipt
            let background = self.model.ambientMode
            self.lastChoiceTime = ProcessInfo.processInfo.systemUptime
            let delivered = self.onSubmitQuickCommand?(text) == true
            guard self.commandIsOpen, self.model.commandSession == session else { return }
            if let taskID {
                if delivered {
                    self.closeQuickCommand(keepingDraft: false)
                    // A visible task row shows its live queue status. For a
                    // collapsed row give a short, explicitly local receipt.
                    if let receipt { self.showReceipt(receipt, over: background) }
                } else if !self.model.commandUnavailable, self.desktopTasks.contains(where: { $0.id == taskID }) {
                    self.model.queueFailed = true
                    self.needsRemeasure = true
                } else {
                    self.setCommandRecipient(nil)
                }
            } else if delivered {
                self.beginReplyHold(source: recipient)
                self.closeQuickCommand()
                self.showReceipt(.init(state: .delivered, text: "已传给 \(recipient)"), over: background)
            } else {
                self.model.commandUnavailable = true
                self.needsRemeasure = true
            }
        }
        model.onCloseQuickCommand = { [weak self] in
            guard self?.panel.isComposing == false else { return }
            self?.closeQuickCommand()
        }
        model.onMeasuredSizeChanged = { [weak self] size in
            guard let self else { return }
            self.reportedPanelSize = size
            if self.hasValidMeasuredSize(size) {
                self.applyMeasuredSize(size)
            }
        }
    }

    private func hasValidMeasuredSize(_ size: CGSize) -> Bool {
        size.width >= Self.minContentWidth && size.height >= Self.minContentHeight
    }

    private func applyMeasuredSize(_ raw: CGSize) {
        let nextSize = CGSize(width: ceil(raw.width), height: ceil(raw.height))
        let oldWidth = measuredPanelSize.width
        if abs(nextSize.width - measuredPanelSize.width) > 0.5 || abs(nextSize.height - measuredPanelSize.height) > 0.5 {
            if oldWidth > 0, let current = currentVisualOrigin {
                let deltaW = nextSize.width - oldWidth
                // Preserve the edge nearest the pet as a question shrinks to
                // a receipt or grows back into a text field.
                let deltaH = pinnedAnchor != nil && model.tailDirection == .up
                    ? nextSize.height - measuredPanelSize.height : 0
                currentVisualOrigin = CGPoint(x: current.x - deltaW / 2, y: current.y - deltaH)
            }
            measuredPanelSize = nextSize
        }
        needsRemeasure = false
    }

    private func handleEscape() {
        if model.quickCommandOpen {
            closeQuickCommand()
        } else if let ask = model.displayedAsk {
            model.onDismissAsk?(ask.id)
        } else if model.showsTaskCard && model.tasksExpanded {
            model.tasksExpanded = false
        }
    }

    private func updatePanelInteractionState() {
        updateTaskHitTesting(at: NSEvent.mouseLocation)
        let needsKey = model.needsKeyFocus
        if panel.allowKeyFocus != needsKey {
            panel.allowKeyFocus = needsKey
            if !needsKey && panel.isKeyWindow {
                panel.resignKey()
            }
        }
    }

    private func updateTaskHitTesting(at point: CGPoint) {
        let interactive = model.showsTaskCard ? contains(point) : model.isInteractive
        // A transparent panel may stop receiving SwiftUI hover exits as
        // soon as its hit region is left. Use the same test as the clicks.
        let paused = interactive && model.showsTaskCard && !model.tasksExpanded && model.receivers.count > 1
        if model.glancePaused != paused { model.glancePaused = paused }
        if panel.ignoresMouseEvents != !interactive {
            panel.ignoresMouseEvents = !interactive
        }
        if panel.acceptsMouseMovedEvents != interactive {
            panel.acceptsMouseMovedEvents = interactive
        }
    }

    // A local acknowledgement may briefly cover unchanged background progress.
    // A newly arrived question, message or progress update always takes priority.
    private func showReceipt(_ message: PawTaskReceipt, over background: PawOverlayMode) {
        guard allowsReplies, model.mode == .none || model.mode == background else { return }
        model.receipt = message
        needsRemeasure = true
        let expiry = DispatchWorkItem { [weak self] in
            guard let self, case .receipt = self.model.mode else { return }
            self.clearReceipt()
            self.needsRemeasure = true
            if self.model.mode == .none { self.hidePanel() }
        }
        receiptExpiry = expiry
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: expiry)
    }

    private func clearReceipt() {
        guard model.receipt != nil else { return }
        receiptExpiry?.cancel()
        receiptExpiry = nil
        model.receipt = nil
    }

    private func hidePanel() {
        clearReceipt()
        if panel.isKeyWindow {
            panel.resignKey()
        }
        if panel.isVisible {
            panel.orderOut(nil)
        }
        releaseAnchor()
    }

    private func releaseAnchor() {
        currentVisualOrigin = nil
        fittedCrown = nil
        pinnedAnchor = nil
        replyHold = nil
        presentedScreen = nil
        compactHeight = nil
        lastAnchorTime = nil
        hasSnappedForCurrentVisibility = false
        measuredPanelSize = .zero
        reportedPanelSize = .zero
        needsRemeasure = true
    }

    private func remeasureFittingSize() {
        guard needsRemeasure || !hasValidMeasuredSize(measuredPanelSize) else { return }
        hostingView.invalidateIntrinsicContentSize()
        hostingView.layoutSubtreeIfNeeded()
        let fitting = hostingView.fittingSize
        if hasValidMeasuredSize(fitting) {
            applyMeasuredSize(fitting)
        } else if hasValidMeasuredSize(reportedPanelSize) {
            applyMeasuredSize(reportedPanelSize)
        } else {
            needsRemeasure = true
        }
    }

    private struct Placement {
        let visualOrigin: CGPoint
        let tailDirection: PawTailDirection
        var sideY: CGFloat?
    }

    private func resolvePlacement(
        petPoint: CGPoint,
        petScale: Double,
        visualSize: CGSize,
        screen: CGRect,
        avoidRects: [CGRect],
        crown: CGPoint? = nil
    ) -> Placement? {
        let visible = screen.insetBy(dx: 2, dy: 4)
        let safe = visible.insetBy(dx: 12, dy: 12)
        guard safe.width >= visualSize.width, safe.height >= visualSize.height else { return nil }

        // Include the visible sprite even if there are no typing obstacles.
        // Merely clamping an "above" slot to the screen would cover its face.
        let petFrame = CGRect(
            x: petPoint.x - petScale * 58 - 8,
            y: petPoint.y - petScale * 64 - 10,
            width: petScale * 116 + 16,
            height: petScale * 138 + 20
        )
        let obstacles = avoidRects.filter { $0.intersects(screen) }.map {
            // A transparent shadow is still part of an interactive NSPanel's
            // hit area. Keep even that margin clear of the native candidates.
            $0.insetBy(dx: -PawOverlayLayoutMetrics.shadowHorizontalPad - 1,
                       dy: -PawOverlayLayoutMetrics.shadowBottomPad - 1)
        }
        func fits(_ rect: CGRect) -> Bool {
            safe.contains(rect) && !rect.intersects(petFrame) && !obstacles.contains(where: rect.intersects)
        }
        func placement(_ rect: CGRect) -> Placement {
            Placement(visualOrigin: rect.origin, tailDirection: rect.midY > petPoint.y ? .down : .up)
        }
        if let crown {
            // Prefer the sky just off one ear. At the menu bar, slide the
            // cloud beside the head and turn the two puffs towards the ear.
            let w = visualSize.width, h = visualSize.height
            let reach = PawThoughtMetrics.offset
            let room = safe.maxX - crown.x
            let sky = safe.maxY - crown.y
            let priorLeft = model.tailOffset > 0 && presentedScreen == screen
            // Reserve the same side for the entire animation, including the
            // wider list. A small hysteresis keeps walking pets from flipping.
            let full = min(model.cardWidth, 288)
            let reachNeeded = sky < 310 ? full + 48 * petScale + 4 : full / 2 + reach
            let preferLeft = room < min(safe.width / 2, reachNeeded) + (priorLeft ? 16 : 0)
            let sides: [CGFloat] = preferLeft ? [-1, 1] : [1, -1]
            func clear(_ slot: CGRect) -> Bool {
                // A fractional animation frame ending on the menu bar can
                // otherwise miss containment by one floating point ULP.
                safe.insetBy(dx: -0.001, dy: -0.001).contains(slot) && !obstacles.contains(where: slot.intersects)
            }
            func edge(_ side: CGFloat) -> CGFloat {
                let padding = max(16, 27 * petScale) + 11
                return side > 0 ? max(crown.x + padding, petPoint.x + 48 * petScale + 3)
                                : min(crown.x - padding, petPoint.x - 48 * petScale - 3) - w
            }
            // Move towards the adjacent free column before the panel grows
            // past the top edge. Its top then stays flush with the safe area.
            let t = min(1, max(0, (h - sky + 44) / 58))
            let turn = t * t * (3 - 2 * t)
            for side in sides {
                let x = min(safe.maxX - w, max(safe.minX, crown.x + side * reach - w / 2))
                guard (x + w / 2 - crown.x) * side >= 0 else { continue }
                let sideX = edge(side)
                let hasRoom = sideX >= safe.minX && sideX + w <= safe.maxX
                if !hasRoom && h > sky { continue }
                let slot = CGRect(x: hasRoom ? x + (sideX - x) * turn : x,
                                  y: min(crown.y, safe.maxY - h), width: w, height: h)
                if clear(slot) {
                    let puff = h - max(0, h - sky) - 1
                    return Placement(visualOrigin: slot.origin, tailDirection: .down,
                                     sideY: turn > 0 && hasRoom ? max(10, puff) : nil)
                }
            }
            for side in sides {
                let y = min(safe.maxY - h, max(safe.minY, crown.y - h + 20))
                let beside = CGRect(x: edge(side), y: y, width: w, height: h)
                if clear(beside) {
                    let puff = (beside.maxY - crown.y - 1).rounded()
                    return Placement(visualOrigin: beside.origin, tailDirection: .down,
                                     sideY: min(h - PawThoughtMetrics.trail - 7, max(10, puff)))
                }
            }
        }
        if pinnedAnchor != nil, presentedScreen == screen, let origin = currentVisualOrigin {
            let slot = CGRect(origin: origin, size: visualSize)
            if fits(slot) { return placement(slot) }
        }

        let x = min(safe.maxX - visualSize.width, max(safe.minX, petPoint.x - visualSize.width * 0.5))
        for y in [petFrame.maxY, petFrame.minY - visualSize.height] {
            let slot = CGRect(origin: CGPoint(x: x, y: y), size: visualSize)
            if fits(slot) { return placement(slot) }
        }

        // Use the same gap search as the typing companions for side slots,
        // narrow displays, and stacked candidate windows on either side.
        if let gap = Perch.choose(visible: visible, size: visualSize,
                                  obstacles: obstacles + [petFrame], near: petPoint, previous: nil) {
            return placement(gap)
        }
        // On very small displays keep the controls usable even if a portion
        // of the pet has to be behind the bubble. Never cover the editor.
        return Perch.choose(visible: visible, size: visualSize,
                            obstacles: obstacles, near: petPoint, previous: nil).map(placement)
    }
}
