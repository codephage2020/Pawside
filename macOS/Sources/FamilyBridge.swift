import AppKit
import QuartzCore

extension Family {
    // MARK: - AI Bridge & Embodied Pet Overlay

    private func slotKey(for pet: Pet) -> String {
        switch pet {
        case .bai: return "bai"
        case .liu: return "liu"
        case .fan: return "fan"
        case .guest(let index, _): return "guest-\(index)"
        }
    }

    func displayName(for pet: Pet) -> String {
        if let slot = rosterSlots.first(where: { $0.slot == pet }) {
            return slot.displayName
        }
        if let custom = PhotoPet.custom(for: pet)?.record {
            return custom.name
        }
        return pet.name
    }

    private func actionMember(for pet: Pet) -> RosterMember {
        if let slot = rosterSlots.first(where: { $0.slot == pet }) { return slot.member }
        return PhotoPet.custom(for: pet).map { .custom(id: $0.record.id) } ?? .builtin(pet)
    }

    private func savedActions(for pet: Pet) -> [PawCustomAction] {
        let member = actionMember(for: pet)
        let saved = PawCustomAction.load(member.id, from: prefs).filter { action in
            action.sheet.map { PawActionFrames.available($0, owner: member.id) } ?? true
        }
        guard saved.contains(where: \.usesExtraFrames) else { return saved }
        let custom = PhotoPet.custom(for: pet)
        let extra = member.isCustom ? custom?.hasInbetweens == true : Portraits.hasExtraFrames(pet, custom: nil)
        return extra ? saved : saved.filter { !$0.usesExtraFrames }
    }

    func playSavedAction(_ name: String, member: RosterMember, source: String? = nil) -> Bool {
        guard let buddy = active.first(where: { actionMember(for: $0.sprite.pet) == member }),
              let action = savedActions(for: buddy.sprite.pet).first(where: { $0.name == name }) else { return false }
        return react(.custom(action), buddy: buddy, source: source)
    }

    private func activeRosterDescriptors() -> [PawPetDescriptor] {
        if !rosterSlots.isEmpty {
            return rosterSlots.map { slot in
                PawPetDescriptor(
                    id: slot.record?.id ?? slotKey(for: slot.slot),
                    name: slot.displayName,
                    kind: slot.isDog ? "dog" : "cat",
                    slot: slotKey(for: slot.slot),
                    isCustom: slot.record != nil,
                    customActions: savedActions(for: slot.slot).map(\.name)
                )
            }
        }
        return active.map { buddy in
            let pet = buddy.sprite.pet
            let custom = PhotoPet.custom(for: pet)?.record
            return PawPetDescriptor(
                id: custom?.id ?? slotKey(for: pet),
                name: custom?.name ?? pet.name,
                kind: (custom?.dog ?? pet.dog) ? "dog" : "cat",
                slot: slotKey(for: pet),
                isCustom: custom != nil,
                customActions: savedActions(for: pet).map(\.name)
            )
        }
    }

    private func resolveBuddy(for selector: String?) -> Buddy? {
        guard let raw = selector?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return active.first
        }
        let lower = raw.lowercased()
        for buddy in active {
            let pet = buddy.sprite.pet
            if slotKey(for: pet) == lower || displayName(for: pet).lowercased() == lower {
                return buddy
            }
            if let slot = rosterSlots.first(where: { $0.slot == pet }) {
                if slot.displayName.lowercased() == lower || slot.record?.id.lowercased() == lower {
                    return buddy
                }
            }
            if let custom = PhotoPet.custom(for: pet)?.record {
                if custom.id.lowercased() == lower || custom.name.lowercased() == lower {
                    return buddy
                }
            }
        }
        return nil
    }

    @objc func openPlugins() {
        MainActor.assumeIsolated {
            self.popover?.close()
            self.appState.openPlugins()
        }
    }

    @objc func openAIHub() {
        MainActor.assumeIsolated {
            self.popover?.close()
            self.appState.openAIHub()
        }
    }

    func addAIItems(to menu: NSMenu) {
        MainActor.assumeIsolated {
            let plugins = menu.addItem(withTitle: PawL10n.tr("插件…", "Plugins…"), action: #selector(openPlugins), keyEquivalent: "")
            plugins.target = self
            plugins.image = NSImage(systemSymbolName: "puzzlepiece.extension", accessibilityDescription: nil)
            let count = self.appState.pendingAskCount
            let title = count > 0 ? PawL10n.tr("AI 互联 · \(count) 个问题待回复…", "AI Hub · Pending questions (\(count))…") : PawL10n.tr("AI 互联…", "AI Hub…")
            let item = menu.addItem(withTitle: title, action: #selector(openAIHub), keyEquivalent: "")
            item.target = self
            item.image = NSImage(systemSymbolName: count > 0 ? "questionmark.bubble.fill" : "bubble.left.and.bubble.right", accessibilityDescription: nil)
            if !self.appState.bridgeQuiet {
                for receiver in self.appState.receivers {
                    let title = (receiver.isDesktopTask ? PawL10n.tr("补充给 ", "Add instructions for ") : PawL10n.tr("传话给 ", "Send a message to ")) + receiver.displayName + "…"
                    let reply = menu.addItem(withTitle: title, action: #selector(replyFromMenu(_:)), keyEquivalent: "")
                    reply.target = self
                    reply.representedObject = receiver.id
                    reply.image = NSImage(systemSymbolName: "paperplane", accessibilityDescription: nil)
                }
            }
        }
    }

    @objc private func replyFromMenu(_ item: NSMenuItem) {
        guard let id = item.representedObject as? String else { return }
        MainActor.assumeIsolated { self.composeCommand(id: id) }
    }

    @MainActor private func composeCommand(id: String) {
        popover?.close()
        guard !bridgeHub.quiet, let receiver = bridgeHub.receivers.first(where: { $0.id == id }),
              receiver.expiresAt > Date(),
              !petOverlay.commandIsOpen || commandReceiverID == id else {
            openAIHub()
            return
        }
        commandReceiverID = id
        petOverlay.setCommandRecipient(receiver.source, expiresAt: receiver.expiresAt)
        if !petOverlay.commandIsOpen { petOverlay.toggleQuickCommand(receiverID: id) }
        if !paused { frame() }
    }

    @discardableResult
    private func react(_ gesture: PawReaction.Gesture, pet selector: String?, source: String? = nil) -> Bool {
        guard let buddy = resolveBuddy(for: selector) else { return false }
        return react(gesture, buddy: buddy, source: source)
    }

    private func react(_ gesture: PawReaction.Gesture, buddy: Buddy, source: String? = nil) -> Bool {
        guard !paused, !previewing, !parked, !writing.active, !throwing, mousePlay == nil,
              pursuit == nil, photoRequest == nil, shiftSession == nil, scene == nil,
              !deskTime.isFocusing, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return false }
        let time = now()
        guard typing.sample(time).level == 0 else { return false }
        pluginGestureOwner = nil
        reaction = PawReaction(pet: buddy.sprite.pet, gesture: gesture, start: time,
                               duration: gesture.duration(tempo: PhotoTempo.current.factor), agentSource: source)
        lastMove = time
        wakeForAction()
        return true
    }

    @MainActor func refreshTypingScope() {
        let plugins = bridgeHub.plugins
        clickInput.trackTyping = keyboardEnabled && plugins.readsTyping(in: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
        previousCount = keyCount()
        lastClick = nil
        clickOwner = 0
        if pluginBeatOwner == nil {
            endWriting()
            typing = KeyMotion()
        }
    }

    // A beat is an application event. It never probes the user's keyboard,
    // starts text-field tracking, ends a game or moves the caret.
    private func playPluginMotion(_ owner: String, action: PawPlugin.Action) -> Bool {
        if action == .type {
            guard !paused, !previewing, !parked, !writing.active, !throwing, mousePlay == nil,
                  pursuit == nil, photoRequest == nil, shiftSession == nil, scene == nil,
                  !deskTime.isFocusing, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
                  !active.isEmpty else { return false }
            let t = now()
            guard pluginBeatOwner == owner || typing.sample(t).level == 0 else { return false }
            reaction = nil
            pluginBeatOwner = owner
            typing.hit(t + (active.first?.nap ?? 0) * 0.14)
            lastMove = t
            wakeForAction()
            return true
        }
        let gesture: PawReaction.Gesture? = action == .think ? .think : PawReaction.Gesture(action: action.rawValue)
        guard let gesture, react(gesture, pet: nil) else { return false }
        pluginGestureOwner = owner
        return true
    }

    private func handleBridgeAct(_ req: PawActRequest) -> Bool {
        let action = req.action.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if action == "custom" {
            // The authenticated bridge resolves unique names to the active roster ID first.
            guard let target = req.pet, let name = req.value,
                  let buddy = active.first(where: {
                      let pet = $0.sprite.pet
                      return (actionMember(for: pet).customID ?? slotKey(for: pet)) == target
                  }) else { return false }
            return playSavedAction(name, member: actionMember(for: buddy.sprite.pet), source: req.source)
        }
        if let gesture = PawReaction.Gesture(action: action) {
            return react(gesture, pet: req.pet, source: req.source)
        }
        switch action {

        case "bubbles":
            if bubbles == nil { toggleBubbles() }
            syncAppState()
            return true
        case "feather":
            if mousePlay == nil || bubbles != nil { togglePlay() }
            syncAppState()
            return true
        case "fetch":
            if !throwing { toggleFetch() }
            syncAppState()
            return true
        case "stop_play":
            endPlay()
            syncAppState()
            return true
        case "show":
            if paused { paused = false; show() }
            return true
        case "hide":
            if !paused { paused = true; show() }
            return true
        case "corner":
            let raw = req.value?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
            let tag: Int
            switch raw {
            case "follow", "0": tag = 0
            case "left", "1": tag = 1
            case "right", "2": tag = 2
            default: return false
            }
            let item = NSMenuItem(); item.tag = tag
            setCorner(item)
            return true
        case "focus_start":
            guard deskTime.activeFocus == nil,
                  let minutes = Int(req.value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "25"),
                  (1...180).contains(minutes) else { return false }
            endPlay()
            deskTime.startFocus(minutes: minutes)
            syncAppState()
            return deskTime.isFocusing && deskTime.activeFocus?.minutes == minutes
        case "focus_stop":
            deskTime.endFocus()
            syncAppState()
            return true
        case "select_pet":
            let raw = (req.value ?? req.pet)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let lower = raw.lowercased()
            guard !lower.isEmpty else { return false }
            switch lower {
            case "trio", "all", "三只一起":
                applyRoster(.trio)
                return true
            case "bai", "小白":
                applyRoster(ActiveRoster(members: [.builtin(.bai)]))
                return true
            case "liu", "66":
                applyRoster(ActiveRoster(members: [.builtin(.liu)]))
                return true
            case "fan", "饭团":
                applyRoster(ActiveRoster(members: [.builtin(.fan)]))
                return true
            default:
                if let rec = PetRecord.list().first(where: { $0.id.lowercased() == lower || $0.name.lowercased() == lower }) {
                    applyRoster(ActiveRoster(members: [.custom(id: rec.id)]))
                    return true
                }
                return false
            }
        default:
            return false
        }
    }

    func setupBridge() {
        MainActor.assumeIsolated {
            self.bridgeHub.onSnapshotBase = { [weak self] in
                guard let self else {
                    return PawBridgeHub.BaseState(hidden: false, corner: "follow", size: "medium", focusing: false, focusRemaining: nil, roster: [])
                }
                return PawBridgeHub.BaseState(
                    hidden: self.paused,
                    corner: ["follow", "left", "right"][min(2, max(0, self.corner))],
                    size: ["medium", "mini", "large"][min(2, max(0, self.size))],
                    focusing: self.deskTime.isFocusing,
                    focusRemaining: self.deskTime.activeFocus.map { Int($0.remaining(Date())) },
                    roster: self.activeRosterDescriptors()
                )
            }
            let codexPointer = PawCodexPointer(wardrobeRevision: { [weak self] in
                self?.appState.wardrobeRevision ?? 0
            }) { [weak self] in
                guard let self, !self.smoke, !self.paused, !self.active.isEmpty,
                      !(self.bridgeHub.settings.quietDuringFocus && self.deskTime.isFocusing) else { return nil }
                return self.appState.primarySlot ?? self.rosterSlots.first
            }
            self.bridgeHub.plugins.onCodexPointerChanged = { codexPointer.configure($0) }
            self.bridgeHub.plugins.onBindingsChanged = { [weak self] in
                self?.refreshTypingScope()
            }
            self.bridgeHub.plugins.onMotion = { [weak self] owner, action in
                self?.playPluginMotion(owner, action: action) ?? false
            }
            self.bridgeHub.plugins.onStopMotion = { [weak self] owner in
                guard let self else { return }
                if self.pluginBeatOwner == owner {
                    self.typing = KeyMotion()
                    self.pluginBeatOwner = nil
                }
                if self.pluginGestureOwner == owner {
                    self.reaction = nil
                    self.pluginGestureOwner = nil
                }
            }
            let drawings = PawDrawingInbox(lookup: { [weak self] target in
                guard let self else { return nil }
                for buddy in self.active {
                    let slot = buddy.sprite.pet
                    let member = self.actionMember(for: slot)
                    guard target == (member.customID ?? self.slotKey(for: slot)),
                          let art = PawActionArtwork(member: member, photo: PhotoPet.custom(for: slot)) else { continue }
                    return PawDrawingInbox.Target(owner: member.id, displayName: self.displayName(for: slot),
                                                  poses: art.frames)
                }
                return nil
            }, installed: { [weak self] _, owner, name in
                guard let self else { return false }
                self.appState.showToast(PawL10n.tr("已保存新动作「\(name)」", "Saved the new action “\(name)”"))
                guard !self.paused, !(self.bridgeHub.settings.quietDuringFocus && self.deskTime.isFocusing),
                      let buddy = self.active.first(where: { self.actionMember(for: $0.sprite.pet).id == owner })
                else { return false }
                return self.playSavedAction(name, member: self.actionMember(for: buddy.sprite.pet))
            })
            self.bridgeHub.onDrawing = { drawings.handle($0) }
            self.bridgeHub.onCancelDrawings = { drawings.reset() }
            if !self.smoke {
                let links = self.appState.petLinks
                links.start(state: self.appState)
                self.bridgeHub.onPetLink = { links.handle($0) }
                self.bridgeHub.onCancelPetLinks = { links.cancelRequests() }
            }
            self.bridgeHub.onAct = { [weak self] req in
                self?.handleBridgeAct(req) ?? false
            }
            self.bridgeHub.onPlaySoundForPet = { [weak self] selector in
                guard let self else { return }
                let pet = self.resolveBuddy(for: selector)?.sprite.pet ?? self.active.first?.sprite.pet ?? .bai
                _ = self.playVoice(pet, explicit: true)
            }
            self.bridgeHub.onMoodReaction = { [weak self] mood, selector in
                guard let self, !self.smoke,
                      let gesture = PawReaction.Gesture(mood: mood, holdingPosition: self.petOverlay.isHoldingPosition)
                else { return }
                self.react(gesture, pet: selector)
            }

            self.bridgeHub.onStateChanged = { [weak self] in
                self?.syncBridgeToUI()
            }
            self.bridgeHub.onUndelivered = { [weak self] source, messages, count in
                self?.appState.inboxDrafts.restoreUnsent(messages, source: source, unconfirmedCount: count)
            }

            self.petOverlay.onResolveAsk = { [weak self] id, actionId, actionLabel, text in
                self?.bridgeHub.resolveAsk(id: id, status: "answered", actionId: actionId, actionLabel: actionLabel, text: text)?.status == "answered"
            }
            self.petOverlay.onDismissAsk = { [weak self] id in
                _ = self?.bridgeHub.resolveAsk(id: id, status: "dismissed")
            }
            self.petOverlay.onPickIME = { [weak self] hintId, action in
                self?.bridgeHub.pickIMESuggestion(hintId: hintId, action: action)
            }
            self.petOverlay.onDismissIME = { [weak self] in
                self?.bridgeHub.dismissIMEHint()
            }
            self.petOverlay.onDismissPluginStatus = { [weak self] status in
                self?.bridgeHub.dismissPluginStatus(status)
            }
            self.petOverlay.onComposeCommand = { [weak self] id in
                self?.composeCommand(id: id)
            }
            self.petOverlay.desktopTaskURL = { [weak self] id in self?.bridgeHub.codex.threadURL(for: id) }
            self.petOverlay.localTaskName = { [weak self] source in self?.bridgeHub.codex.taskName(for: source) }
            self.petOverlay.onUnsentTaskDraft = { [weak self] source, text in
                guard let self, self.bridgeHub.isRunning, self.bridgeHub.settings.allowCodexTasks else { return }
                self.appState.inboxDrafts.restoreUnsent([text], source: source)
            }
            self.petOverlay.onSubmitQuickCommand = { [weak self] text in
                guard let self, let id = self.commandReceiverID,
                      self.bridgeHub.sendCommand(text, to: id) else { return false }
                self.commandReceiverID = nil
                return true
            }

            self.appState.bridgeHub = self.bridgeHub
            self.appState.onComposeCommand = { [weak self] id in self?.composeCommand(id: id) }

            self.lastNotifiedFocusing = self.deskTime.isFocusing
            if !self.smoke {
                let path = PawBridgePaths.bundledCLIPath
                if let executable = PawAgentSetup(cliPath: path).desktopCodex {
                    let setup = PawCodexSetup(cliPath: path)
                    self.bridgeHub.codex.inspectThread = { id in
                        await withCheckedContinuation { continuation in
                            DispatchQueue.global(qos: .utility).async {
                                let context = setup.threadInfo(id, codex: executable).map {
                                    PawTaskContext.codex(title: $0.name, model: $0.model, effort: $0.reasoningEffort)
                                }
                                continuation.resume(returning: context)
                            }
                        }
                    }
                }
                self.bridgeHub.codex.bindLiveTurn = { await PawCodexSteering.bind(threadID: $0) }
            }
            self.bridgeHub.start(testing: self.smoke)
            self.refreshTypingScope()
            if !self.smoke {
                let service = PawTextService(hub: self.bridgeHub, openHub: { [weak self] in self?.openAIHub() })
                self.textService = service
                NSApp.servicesProvider = service
            }
            self.bridgeStarted = true
            self.syncBridgeToUI()
        }
    }

    func syncBridgeToUI() {
        MainActor.assumeIsolated {
            let hub = self.bridgeHub
            let state = self.appState
            let quiet = hub.quiet || !hub.settings.enabled
            // An installed input source rule runs locally even with the AI bridge off.
            let overlayQuiet = hub.quiet || (!hub.settings.enabled && !hub.hasLocalInputHint)
            let allowsReplies = hub.settings.enabled && hub.settings.allowInteractiveAsk
            let progress = hub.displayStatuses
            if hub.quiet { self.reaction = nil }
            if quiet || !allowsReplies {
                self.commandReceiverID = nil
            } else if let id = self.commandReceiverID {
                let receiver = hub.receivers.first { $0.id == id }
                self.petOverlay.setCommandRecipient(receiver?.source, expiresAt: receiver?.expiresAt)
            }
            self.petOverlay.sync(
                bubble: quiet ? nil : hub.activeBubble,
                statuses: quiet ? [] : progress,
                ask: hub.pendingAsk,
                imeHint: overlayQuiet ? nil : hub.activeIMEHint,
                receivers: hub.receivers,
                allowsReplies: allowsReplies,
                allowsCodexTasks: hub.settings.allowCodexTasks,
                quiet: overlayQuiet,
                askOutcome: hub.resolvedAskStatus(id:)
            )
            if state.bridgeRunning != hub.isRunning { state.bridgeRunning = hub.isRunning }
            if state.bridgeQuiet != quiet { state.bridgeQuiet = quiet }
            state.inboxDrafts.sync(hub)
            let note = quiet ? nil : PawMeadowNote(hub: hub) { self.resolveBuddy(for: $0)?.sprite.pet }
            if state.meadowNote != note { state.meadowNote = note }
            if state.activeAgentCount != hub.activeStatuses.count { state.activeAgentCount = hub.activeStatuses.count }
            let summary = progress.primaryStatus.map { "\(hub.codex.localName(for: $0.source)) · \($0.label)" }
            if state.activeAgentSummary != summary { state.activeAgentSummary = summary }
            if state.pendingAskCount != hub.questions.count || state.receivers != hub.receivers {
                state.pendingAskCount = hub.questions.count
                state.receivers = hub.receivers
                self.pendingNotice = state.pendingAskCount > 0 || !hub.receivers.isEmpty ? " · " + state.bridgeNotice : ""
                let symbol = state.pendingAskCount > 0 ? "questionmark.bubble.fill"
                    : (!state.receivers.isEmpty ? "paperplane.fill" : "pawprint.fill")
                self.status.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "爪爪")
                self.updatePresence()
            }
        }
    }

    func updatePetOverlayAnchor(screen: CGRect? = nil, isTyping: Bool = false, hidden: Bool? = nil) {
        let shouldHide = hidden ?? (paused || previewing)
        MainActor.assumeIsolated {
            let hub = self.bridgeHub
            let target = hub.overlayTarget(
                visibleReceivers: self.petOverlay.presentedReceivers,
                editingReceiverID: self.petOverlay.commandIsOpen ? self.commandReceiverID : nil
            )
            let recipient = self.resolveBuddy(for: target.pet) ?? self.active.first
            for actor in self.active {
                let pet = actor.sprite.pet
                let gesture = self.reaction?.pet == pet ? self.reaction?.agentSource : nil
                var source = gesture ?? (actor === recipient ? target.source : nil)
                if !hub.settings.enabled || hub.quiet { source = nil }
                let number = source.flatMap { hub.codex.outfitNumber(for: $0) }
                actor.sprite.dress(for: source, number: number, member: self.actionMember(for: pet),
                                   revision: self.appState.wardrobeRevision)
            }
            guard let buddy = recipient else {
                let fallbackScreen = screen ?? NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
                self.petOverlay.updateAnchor(
                    petPoint: CGPoint(x: fallbackScreen.midX, y: fallbackScreen.midY),
                    petScale: self.zoom,
                    screen: fallbackScreen,
                    avoidRects: self.writing.currentAvoidRects,
                    isTyping: isTyping,
                    hidden: true
                )
                return
            }
            let targetScreen = screen
                ?? NSScreen.screens.first(where: { $0.frame.contains(buddy.pos) })?.visibleFrame
                ?? NSScreen.main?.visibleFrame
                ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
            let track = !shouldHide && self.petOverlay.usesThoughtCloud
            for companion in self.active {
                let enabled = track && companion === buddy
                if companion.sprite.transition.tracksThought != enabled {
                    companion.sprite.transition.tracksThought = enabled
                }
            }
            self.petOverlay.updateAnchor(
                petPoint: buddy.pos,
                petScale: buddy.sprite.factor,
                screen: targetScreen,
                avoidRects: self.writing.currentAvoidRects,
                isTyping: isTyping,
                hidden: shouldHide,
                caretRect: self.writing.currentCaret,
                crownOffset: buddy.sprite.transition.thoughtCrown
            )
        }
    }
}
