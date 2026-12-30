import AppKit
import QuartzCore

extension Family {
    // MARK: - Shift Change (宠物换班互动)

    private func allShiftCandidates() -> [RosterMember] {
        return PetRecord.list().map { RosterMember.custom(id: $0.id) } + Pet.allCases.map { RosterMember.builtin($0) }
    }

    func makeShiftActorSpec(from slot: RosterSlot) -> ShiftActorSpec {
        let customPet = slot.record.flatMap { photoCache[$0.id] ?? PhotoPet.custom(for: slot.slot) }
        let vpet: VoicePet
        if let rec = slot.record {
            vpet = personalVoice(rec)
        } else {
            vpet = VoicePet.trio[slot.slot.modelIndex]
        }
        return ShiftActorSpec(
            member: slot.member,
            slot: slot.slot,
            custom: customPet,
            name: slot.displayName,
            isDog: slot.isDog,
            voicePet: vpet
        )
    }

    func shiftToNext(forceStyle: ShiftStyle? = nil) {
        // A squad has no implicit outgoing member. Let the user choose.
        if (pendingRoster ?? activeRoster).members.count > 1 {
            openHouse()
            MainActor.assumeIsolated { self.appState.showSquadPopover = true }
            return
        }
        let candidates = allShiftCandidates()
        guard candidates.count > 1 else { return }
        let current = (pendingRoster ?? activeRoster).members.first
        let nextMember: RosterMember
        if let current, let idx = candidates.firstIndex(of: current) {
            nextMember = candidates[(idx + 1) % candidates.count]
        } else {
            nextMember = candidates[0]
        }
        shiftToMember(nextMember, forceStyle: forceStyle)
    }

    func shiftToMember(_ member: RosterMember, forceStyle: ShiftStyle? = nil) {
        if paused { paused = false; show() }
        if activeRoster.members == [member] && pendingRoster == nil {
            let name = activeRoster.title(records: PetRecord.list())
            MainActor.assumeIsolated { self.appState.showToast(PawL10n.tr("「\(name)」正在值班中～", "\(name) is already on your desktop.")) }
            return
        }
        applyRoster(ActiveRoster(members: [member]), forceStyle: forceStyle)
    }

    func setShiftStyle(_ style: ShiftStyle) {
        shiftStyle = style
        if !smoke { ShiftStyle.current = style }
        syncAppState()
    }

    func setShiftAutoMinutes(_ minutes: Int) {
        shiftAutoMinutes = max(0, minutes)
        lastAutoShiftAt = now()
        if !smoke { prefs.set(shiftAutoMinutes, forKey: "pawShiftAutoMinutes") }
        syncAppState()
    }

    func toggleShiftAnimate() {
        shiftAnimateOnSwitch.toggle()
        if !smoke { prefs.set(shiftAnimateOnSwitch, forKey: "pawShiftAnimateOnSwitch") }
        syncAppState()
    }

    func toggleShiftSound() {
        shiftSoundEnabled.toggle()
        if !smoke { prefs.set(shiftSoundEnabled, forKey: "pawShiftSoundEnabled") }
        syncAppState()
    }

    func shiftCountdownText() -> String {
        guard shiftAutoMinutes > 0, activeRoster.members.count == 1, pendingRoster == nil else { return "" }
        let total = Double(shiftAutoMinutes) * 60.0
        let remaining = max(0, total - (now() - lastAutoShiftAt))
        let mins = Int(ceil(remaining / 60.0))
        if mins <= 1 { return PawL10n.tr("即将自动换班", "Switching pets soon") }
        return PawL10n.tr("约 \(mins) 分钟后换班", "Next pet in about \(mins) min")
    }

    func checkAutoShift() {
        guard !smoke, shiftAutoMinutes > 0 else { return }
        let text = shiftCountdownText()
        MainActor.assumeIsolated {
            if self.appState.shiftNextText != text { self.appState.shiftNextText = text }
        }
        let interval = Double(shiftAutoMinutes) * 60.0
        guard now() - lastAutoShiftAt >= interval else { return }
        // Respect focus mode, toys, typing, hidden state, and multi-pet squads.
        guard !paused, !previewing, shiftSession == nil,
              !deskTime.isFocusing, mousePlay == nil, !throwing,
              pursuit == nil, !parked, activeRoster.members.count == 1, pendingRoster == nil else { return }
        shiftToNext()
    }

    func beginShiftChange(outgoing: ShiftActorSpec, incoming: ShiftActorSpec, fromSpot: CGPoint, hasSpot: Bool, forceStyle: ShiftStyle?) {
        cancelShiftChange()
        updatePresence()
        endHunt()
        cornerHit = nil
        photoRequest = nil
        endPlay(); endWriting()
        lastClick = nil
        displayToy(nil, 0)
        scene = nil; pendingScene = nil; director.resetDelay(); layerOrder = []
        voices.stop()

        installDesktopSeats()
        for b in buddies {
            b.lastSocial = nil; b.returnStart = -10; b.returnDuration = 0.35; b.nap = 0; b.motion = 0; b.speed = 0; b.wake = -10; b.raised = 0
            b.initialized = false; b.velocity = .zero
            b.sprite.transition.reset()
            b.sprite.transition.discardWardrobe()
            b.panel.orderOut(nil)
        }
        typing = KeyMotion()
        previousCount = paused ? 0 : keyCount()
        if paused || smoke { clickInput.stop() } else { clickInput.start() }

        let cur = NSEvent.mouseLocation
        let screens = NSScreen.screens
        let screen = (hasSpot ? screens.first(where: { $0.frame.contains(fromSpot) }) : nil)
            ?? screens.first(where: { $0.frame.contains(cur) })
            ?? screens.first
        let rect = (fixed ? (cornerScreen ?? screen) : screen)?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 800)

        let deskSpot: CGPoint
        if hasSpot && rect.insetBy(dx: -40, dy: -40).contains(fromSpot) {
            deskSpot = CGPoint(
                x: min(rect.maxX - 40, max(rect.minX + 40, fromSpot.x)),
                y: min(rect.maxY - 60, max(rect.minY + 34, fromSpot.y))
            )
        } else {
            let effectiveCorner = corner == 0 ? 2 : corner
            let f = zoom * incoming.slot.ratio
            if fixed {
                let anchorX = effectiveCorner == 1 ? rect.minX : rect.maxX
                let cornerSide: Double = effectiveCorner == 1 ? 1.0 : -1.0
                deskSpot = CGPoint(x: anchorX + (14 + f * 59) * cornerSide, y: rect.minY + 57 * f)
            } else {
                let cx = min(rect.maxX - 80, max(rect.minX + 80, cur.x))
                let cy = min(rect.maxY - 90, max(rect.minY + 57 * f, cur.y - 41 * f))
                deskSpot = CGPoint(x: cx + (14 + f * 59) * side, y: cy)
            }
        }

        let scenario = ShiftScenario.resolve(style: forceStyle ?? shiftStyle, previous: lastShiftScenario)
        lastShiftScenario = scenario

        shiftOutBuddy.sprite.overridePet = outgoing.slot
        shiftOutBuddy.sprite.overrideCustom = outgoing.custom
        shiftOutBuddy.sprite.forceBuiltin = outgoing.builtin
        shiftOutBuddy.sprite.transition.reset()
        shiftOutBuddy.initialized = false

        shiftInBuddy.sprite.overridePet = incoming.slot
        shiftInBuddy.sprite.overrideCustom = incoming.custom
        shiftInBuddy.sprite.forceBuiltin = incoming.builtin
        shiftInBuddy.sprite.transition.reset()
        shiftInBuddy.initialized = false

        let t = now()
        let finalFacingSide = fixed ? (corner == 1 ? 1.0 : -1.0) : side
        let session = ShiftChangeSession(
            outgoing: outgoing,
            incoming: incoming,
            scenario: scenario,
            deskSpot: deskSpot,
            screenRect: rect,
            finalSide: finalFacingSide,
            zoom: zoom,
            startTime: t
        )
        shiftSession = session
        lastAutoShiftAt = t
        lastMove = t
        MainActor.assumeIsolated {
            self.appState.isShifting = true
            self.appState.showToast(PawL10n.tr("换班中：\(outgoing.name) → \(incoming.name)（\(scenario.title)）", "\(outgoing.name) → \(incoming.name) · \(scenario.title)"), duration: 3.4)
        }
        if !clock.isRunning { startClock() }
        stepShiftChange(t)
        wakeForAction()
    }

    func stepShiftChange(_ t: Double) {
        guard let session = shiftSession else { return }
        if shiftSoundEnabled && !smoke && voicePanel?.editing != true && !deskTime.isFocusing {
            for vpet in session.consumeVoiceCues(at: t) {
                _ = voices.play(voices.sound(vpet))
            }
        }
        let sample = session.sample(at: t)

        // Render outgoing pet
        shiftOutBuddy.pos = sample.outgoing.pos
        shiftOutBuddy.locate(sample.outgoing.pos)
        shiftOutBuddy.initialized = true
        shiftOutBuddy.sprite.factor = sample.outgoing.factor
        shiftOutBuddy.sprite.pose = sample.outgoing.pose
        shiftOutBuddy.sprite.shiftVisual = sample.outgoing.visual
        shiftOutBuddy.panel.alphaValue = sample.outgoing.alpha
        if sample.outgoing.alpha > 0.01 {
            shiftOutBuddy.sprite.needsDisplay = true
            shiftOutBuddy.panel.orderFrontRegardless()
        } else {
            shiftOutBuddy.panel.orderOut(nil)
        }

        // Render incoming pet on top
        shiftInBuddy.pos = sample.incoming.pos
        shiftInBuddy.locate(sample.incoming.pos)
        shiftInBuddy.initialized = true
        shiftInBuddy.sprite.factor = sample.incoming.factor
        shiftInBuddy.sprite.pose = sample.incoming.pose
        shiftInBuddy.sprite.shiftVisual = sample.incoming.visual
        shiftInBuddy.panel.alphaValue = sample.incoming.alpha
        if sample.incoming.alpha > 0.01 {
            shiftInBuddy.sprite.needsDisplay = true
            shiftInBuddy.panel.orderFrontRegardless()
        } else {
            shiftInBuddy.panel.orderOut(nil)
        }

        updatePetOverlayAnchor(hidden: true)

        if sample.finished {
            finishShiftChange(snapToDesk: false, finalFrame: sample.incoming, at: t)
        }
    }

    func finishShiftChange(snapToDesk: Bool, finalFrame: ShiftActorFrame? = nil, at t: Double = now()) {
        guard let session = shiftSession else { return }
        let landingPos = snapToDesk ? session.deskSpot : (finalFrame?.pos ?? shiftInBuddy.pos)
        let landingHeading = finalFrame?.pose.heading ?? (session.finalSide * 0.85)
        let landingFactor = finalFrame?.factor ?? (zoom * session.incoming.slot.ratio)

        cancelShiftChange()

        if let lead = active.first {
            lead.pos = landingPos
            lead.locate(landingPos)
            lead.initialized = true
            lead.velocity = .zero
            lead.angle = landingHeading
            lead.nap = 0; lead.motion = 0; lead.speed = 0; lead.raised = 0
            lead.sprite.factor = landingFactor
            lead.sprite.pose = Pose(t: t, heading: landingHeading)
            lead.sprite.needsDisplay = true
            lead.panel.alphaValue = 1
            lead.panel.orderFrontRegardless()
        }
        lastMove = t
        layerOrder = []
        layers(active.reversed().map { $0.sprite.pet.rawValue })
        syncAppState()
    }

    func cancelShiftChange() {
        guard shiftSession != nil else { return }
        shiftSession = nil
        shiftOutBuddy.panel.orderOut(nil)
        shiftInBuddy.panel.orderOut(nil)
        shiftOutBuddy.sprite.overrideCustom = nil
        shiftInBuddy.sprite.overrideCustom = nil
        shiftOutBuddy.sprite.transition.discardWardrobe()
        shiftInBuddy.sprite.transition.discardWardrobe()
        shiftOutBuddy.sprite.shiftVisual = nil
        shiftInBuddy.sprite.shiftVisual = nil
        MainActor.assumeIsolated { self.appState.isShifting = false }
    }

    func buildShiftMenu() -> NSMenu {
        let m = NSMenu(title: PawL10n.tr("换班", "Switch pets"))
        let nextItem = m.addItem(withTitle: activeRoster.members.count > 1 ? PawL10n.tr("编辑桌面小队…", "Edit desktop squad…") : PawL10n.tr("立即轮换下一位", "Switch to next pet"), action: #selector(shiftNextAction), keyEquivalent: "")
        nextItem.target = self
        nextItem.image = NSImage(systemSymbolName: "arrow.left.arrow.right", accessibilityDescription: nil)
        m.addItem(.separator())

        let records = PetRecord.list()
        for rec in records {
            let member = RosterMember.custom(id: rec.id)
            let item = m.addItem(withTitle: rec.name, action: #selector(shiftPickMember(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = member
            item.state = activeRoster.members == [member] ? .on : .off
        }
        if !records.isEmpty { m.addItem(.separator()) }
        for pet in Pet.allCases {
            let member = RosterMember.builtin(pet)
            let item = m.addItem(withTitle: "\(pet.name)　\(pet.breed)", action: #selector(shiftPickMember(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = member
            item.state = activeRoster.members == [member] ? .on : .off
            item.image = NSImage(size: NSSize(width: 24, height: 24), flipped: true) { _ in
                saved { translate(12, 13); scale(0.22, 0.22); drawPet(pet, Pose(t: 1.2), builtin: true) }
                return true
            }
        }

        m.addItem(.separator())
        let styleMenu = NSMenu(title: PawL10n.tr("换班剧情", "Handoff"))
        for style in ShiftStyle.allCases {
            let si = styleMenu.addItem(withTitle: style.title, action: #selector(shiftPickStyle(_:)), keyEquivalent: "")
            si.target = self; si.tag = style.rawValue
            si.state = shiftStyle == style ? .on : .off
            si.image = NSImage(systemSymbolName: style.icon, accessibilityDescription: nil)
        }
        let styleItem = NSMenuItem(title: PawL10n.tr("换班剧情 · \(shiftStyle.shortTitle)", "Handoff · \(shiftStyle.shortTitle)"), action: nil, keyEquivalent: "")
        styleItem.submenu = styleMenu
        m.addItem(styleItem)

        let autoMenu = NSMenu(title: PawL10n.tr("自动定时换班", "Auto-switch"))
        for (mins, title) in [(0, PawL10n.tr("关闭", "Off")), (15, PawL10n.tr("每 15 分钟", "Every 15 minutes")), (30, PawL10n.tr("每 30 分钟", "Every 30 minutes")), (60, PawL10n.tr("每 60 分钟", "Every hour")), (120, PawL10n.tr("每 2 小时", "Every 2 hours"))] {
            let ai = autoMenu.addItem(withTitle: title, action: #selector(shiftPickAutoInterval(_:)), keyEquivalent: "")
            ai.target = self; ai.tag = mins
            ai.state = shiftAutoMinutes == mins ? .on : .off
        }
        let autoTitle = shiftAutoMinutes > 0 ? PawL10n.tr("自动换班 · 每 \(shiftAutoMinutes) 分钟", "Auto-switch · Every \(shiftAutoMinutes) min") : PawL10n.tr("自动定时换班", "Auto-switch")
        let autoItem = NSMenuItem(title: autoTitle, action: nil, keyEquivalent: "")
        autoItem.submenu = autoMenu
        m.addItem(autoItem)
        return m
    }

}
