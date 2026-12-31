import AppKit
import QuartzCore

// Headless self-verification suite invoked via `Pawside --check`.
extension Family {
    private func testPawCursor() {
        MainActor.assumeIsolated {
            precondition(!self.pawCursorEnabled && !self.appState.pawCursorEnabled)
            PawCursor.testImages()
#if !PAW_LITE
            // A shared pet keeps its fit across agents and parallel Codex tasks.
            var looks = PawAgentLooks()
            looks.add(PawLookTarget.named("写作助手")!)
            let daily = PetWardrobe(hatOffsetY: 5)
            let named = looks.agents.map { looks.wardrobe(for: $0, daily: daily) }
            let slots = (1...8).map { looks.wardrobe(for: .codexSlot($0), daily: daily) }
            precondition(named[0] == slots[0] && named[1] != named[2] && named[0] != named[1] && named[0] != named[2])
            precondition(slots[1...3].allSatisfy { !named.contains($0) })
            for (index, outfit) in slots.enumerated() {
                precondition(outfit.hatOffsetY == 5 && !slots[..<index].contains(outfit))
            }
            looks[.codexSlot(2)] = .daily
            precondition(looks.wardrobe(for: .codexSlot(2), daily: daily) == daily)
            looks.enabled = false
            precondition(looks.wardrobe(for: .claude, daily: daily) == daily)
            print("Agent outfits, parallel Codex slots and daily fit OK")
            // Desktop Computer Use can retain one pointer per target. Exercise
            // the metadata path offline, including a display above the main one.
            func pointer(_ id: CGWindowID, _ x: CGFloat, _ y: CGFloat, size: CGFloat = 126,
                         owner: pid_t = 19, layer: Int = 0, shown: Bool = true,
                         name: String = "", sources: Set<pid_t> = [19]) -> PawCodexHotspot? {
                let rect = CGRect(x: x - 63, y: y - 63, width: size, height: size)
                return PawCodexHotspot(metadata: [
                    kCGWindowOwnerPID as String: owner, kCGWindowNumber as String: id,
                    kCGWindowLayer as String: layer, kCGWindowAlpha as String: 1.0, kCGWindowName as String: name,
                    kCGWindowIsOnscreen as String: shown, kCGWindowBounds as String: rect.dictionaryRepresentation
                ], sources: sources)
            }
            precondition(pointer(0, 1, 1) == nil && pointer(1, 1, 1, size: 128) == nil)
            precondition(pointer(1, 1, 1, owner: 2) == nil && pointer(1, 1, 1, layer: 5) == nil)
            precondition(pointer(1, 1, 1, shown: false) == nil)
            precondition(pointer(1, 1, 1, name: "Other") == nil)
            precondition(pointer(1, 1, 1, name: PawCodexHotspot.surfaceName) != nil)
            let a = pointer(1, 0, 0)!, b = pointer(2, 260, 580)!, moved = pointer(2, -360, -12)!
            let stale = pointer(10, 40, 40)!
            let floating = pointer(11, 80, 80, layer: Int(CGWindowLevelForKey(.floatingWindow)))!
            let overlay = pointer(12, 120, 120, layer: Int(CGWindowLevelForKey(.overlayWindow)))!
            let legacy = pointer(13, 160, 160, owner: 20, sources: [20])!
            precondition(PawCodexHotspot.selectActive([stale, floating, overlay, legacy]) ==
                         [floating, overlay, legacy])
            var current = PawCodexMovement()
            precondition(current.changes(in: [stale, floating]) == [floating])
            let lateStale = pointer(14, 200, 200)!
            precondition(current.changes(in: [floating, lateStale]).isEmpty)
            let displays = [CGRect(x: 0, y: 0, width: 900, height: 640),
                            CGRect(x: -400, y: 640, width: 1100, height: 720)]
            precondition(a.placement(displays: displays)?.below == true)
            precondition(b.placement(displays: displays)?.center == CGPoint(x: 260, y: 60))
            precondition(moved.placement(displays: displays)?.center == CGPoint(x: -360, y: 652))
            precondition(moved.placement(displays: displays)?.flipped == true)
            precondition(moved.placement(displays: [displays[0]]) == nil)
            var motion = PawCodexMovement()
            precondition(motion.changes(in: []).isEmpty && motion.changes(in: []).isEmpty)
            precondition(motion.changes(in: [a, b]).isEmpty && motion.changes(in: [b, a]).isEmpty)
            precondition(motion.changes(in: [a, moved]) == [moved])
            precondition(motion.changes(in: [a]).isEmpty)
            precondition(motion.changes(in: []).isEmpty && motion.changes(in: [a, b]) == [b])
            let promoted = pointer(1, 0, 0, layer: Int(CGWindowLevelForKey(.overlayWindow)))!
            precondition(motion.changes(in: [promoted, b]) == [promoted])
            precondition(motion.changes(in: [a, b]).isEmpty)
            precondition(motion.changes(in: []).isEmpty && motion.changes(in: [a, b]) == [a, b])
            var positions = PawCodexPositions<Int>()
            let same = pointer(3, 0, 0)!
            // Old, transparent cursor windows can share a pixel with a live
            // target. A repeat click belongs to the same application.
            let recent: [CGWindowID: (pid_t?, TimeInterval)] = [1: (41, 1), 3: (42, 2)]
            func matching(_ list: [PawCodexHotspot], _ target: pid_t) -> PawCodexHotspot? {
                PawCodexHotspot.matching(list, owner: 19, target: target, at: .zero) { recent[$0] }
            }
            precondition(matching([same, a], 41) == a && matching([a, same], 42) == same)
            precondition(matching([a, same], 0) == same && matching([same, a], 43) == same)
            precondition(matching([pointer(4, 0, 0)!, a], 43) == a && matching([b], 43) == nil)
            precondition(positions.receive(10, owner: 19, point: a.point, at: 0) == nil)
            precondition(positions.align([a, same], at: 0.01) == [a, same])
            precondition(positions.receive(10, owner: 19, point: b.point, at: 0.02) == nil)
            precondition(positions.align([a, b], at: 0.03) == [a, b])
            precondition(positions.align([a, moved], at: 0.032) == [a, moved])
            precondition(positions.align([], at: 0.035).isEmpty)
            precondition(positions.receive(10, owner: 19, point: moved.point, at: 0.04) == b.window)
            precondition(positions.align([a, b], at: 0.05) == [a, moved])
            precondition(positions.anticipated(b.window, at: 0.05))
            precondition(positions.align([a, b], at: 0.09) == [a, b])
            precondition(!positions.anticipated(b.window, at: 0.09))
            precondition(positions.receive(10, owner: 19, point: moved.point, at: 0.1) == b.window)
            precondition(positions.align([a, moved], at: 0.11) == [a, moved])
            precondition(positions.align([a, b], at: 0.12) == [a, b])
            precondition(!positions.anticipated(b.window, at: 0.12))
            precondition(positions.receive(10, owner: 20, point: moved.point, at: 0.13) == nil)
            precondition(positions.align([a, b], at: 0.14) == [a, b])
            // After ordering out, the same NSPanel may get a new AX element.
            var reappeared = PawCodexPositions<Int>()
            precondition(reappeared.receive(1, owner: 19, point: a.point, at: 0) == nil)
            precondition(reappeared.align([a], at: 0.01) == [a])
            precondition(reappeared.align([], at: 0.02).isEmpty)
            precondition(reappeared.receive(2, owner: 19, point: a.point, at: 0.03) == nil)
            precondition(reappeared.align([a], at: 0.04) == [a])
            precondition(reappeared.receive(2, owner: 19, point: b.point, at: 0.05) == a.window)
            precondition(reappeared.receive(1, owner: 19, point: a.point, at: 0.06) == nil)
            var stride = PawCodexStride()
            stride.observe(.zero, at: 0)
            stride.observe(CGPoint(x: 10, y: 0), at: 0.02)
            precondition(stride.projected(at: 0.025) == CGPoint(x: 20, y: 0))
            precondition(stride.preceding(at: 0.025) == .zero)
            let step = CGPoint(x: 32, y: 0)
            let union = PawCodexStride.coverage(target: CGPoint(x: 65, y: 0), previous: step, sampled: .zero)
            precondition(union.0 == step && union.1 == .zero)
            precondition(PawCodexStride.coverage(target: b.point, previous: step, sampled: .zero).0 == b.point)
            precondition(stride.projected(at: 0.08) == nil && stride.preceding(at: 0.08) == nil)
            stride.observe(b.point, at: 0.09)
            precondition(stride.projected(at: 0.10) == b.point)
            var gesture = PawCodexGesture(at: a.point)
            gesture.send(.move, to: b.point, at: 0)
            precondition(gesture.frame(at: 0.04).phase == .running)
            precondition(gesture.frame(at: 0.16).phase == .idle)
            gesture.send(.move, to: a.point, at: 0.2)
            let jump = gesture.frame(at: 0.2)
            precondition(jump.point == a.point && jump.phase == .running && jump.left)
            precondition(gesture.frame(at: 0.2, reduced: true).point == a.point)
            precondition(gesture.frame(at: 0.5).phase == .idle && gesture.frame(at: 0.5).point == a.point)
            print("Codex immediate landing, Space return and helper position matching OK")
            gesture.send(.down, to: b.point, at: 1)
            gesture.send(.up, to: b.point, at: 1.01)
            precondition(gesture.frame(at: 1.05).phase == .pressing)
            gesture.followSurface(CGPoint(x: b.point.x + 1, y: b.point.y), at: 1.07)
            precondition(gesture.frame(at: 1.12).phase == .pressing)
            precondition(gesture.frame(at: 1.14).phase == .releasing)
            precondition(gesture.frame(at: 1.44).phase == .idle)
            gesture.send(.down, to: b.point, at: 1.5)
            gesture.send(.up, to: b.point, at: 1.5)
            precondition(gesture.frame(at: 1.61).phase == .pressing)
            gesture.send(.down, to: b.point, at: 2)
            precondition(gesture.frame(at: 2.75).phase == .pressing)
            gesture.send(.drag, to: moved.point, at: 2.8)
            let drag = gesture.frame(at: 2.81)
            precondition(drag.phase == .pulling && drag.point == moved.point && drag.left)
            gesture.send(.up, to: moved.point, at: 3)
            precondition(gesture.frame(at: 3).phase == .dropping)
            gesture.send(.down, to: a.point, at: 4)
            gesture.send(.drag, to: b.point, at: 4.0001)
            precondition(gesture.frame(at: 4.00015).point == a.point)
            gesture.send(.up, to: b.point, at: 4.0002)
            let burst = gesture.frame(at: 4.28)
            precondition(burst.phase == .pulling && burst.point.x > a.point.x && burst.point.x < b.point.x)
            precondition(gesture.frame(at: 4.1, reduced: true).point == b.point)
            var direct = gesture
            direct.followSurface(b.point, at: 4.03)
            precondition(direct.frame(at: 4.04).point == a.point && direct.frame(at: 4.28) == burst)
            precondition(direct.frame(at: 4.64).phase == .dropping)
            var following = gesture
            let middle = CGPoint(x: 122, y: 290)
            following.followSurface(middle, at: 4.24)
            let pulling = following.frame(at: 4.25)
            precondition(pulling.phase == .pulling && pulling.point == middle)
            let caughtUp = following.frame(at: 4.43)
            precondition(caughtUp.phase == .pulling && caughtUp.point.x > middle.x && caughtUp.point.x < b.point.x)
            precondition(following.frame(at: 4.58).point == b.point && following.frame(at: 4.58).phase == .dropping)
            precondition(following.frame(at: 4.25, reduced: true).point == b.point)
            precondition(following.frame(at: 5).phase == .idle && following.frame(at: 5).point == b.point)
            following.followSurface(b.point, at: 4.45)
            precondition(following.frame(at: 4.46).phase == .dropping)
            precondition(following.frame(at: 4.8).phase == .idle)
            // A short drag may have already landed when the helper moves
            // forward toward the next click, even after a partial update.
            for partial in [false, true] {
                var short = PawCodexGesture(at: .zero)
                let drop = CGPoint(x: 92, y: 0), next = CGPoint(x: 103, y: -8)
                short.send(.down, to: .zero, at: 0)
                short.send(.up, to: drop, at: 0.001)
                if partial { short.followSurface(CGPoint(x: 40, y: 0), at: 0.05) }
                precondition(short.frame(at: 0.26).phase == .dropping)
                short.followSurface(next, at: 0.468)
                let move = short.frame(at: 0.47)
                precondition(move.phase == .running && move.point == next && !short.held)
                short.send(.down, to: next, at: 0.5)
                short.send(.up, to: next, at: 0.55)
                precondition(short.frame(at: 0.58).phase == .pressing)
                precondition(short.frame(at: 0.64).phase == .releasing)
                precondition(short.frame(at: 0.94).phase == .idle)
            }
            // A 364 pt drag can begin with a 4 pt diagonal before
            // Computer Use curves toward the actual destination.
            var curved = PawCodexGesture(at: .zero)
            let end = CGPoint(x: 364, y: 0)
            curved.send(.down, to: .zero, at: 0)
            curved.send(.up, to: end, at: 0.001)
            let diagonal = CGPoint(x: 4, y: -4)
            curved.followSurface(diagonal, at: 0.04)
            precondition(curved.frame(at: 0.05).point == diagonal)
            curved.followSurface(end, at: 0.34)
            precondition(curved.frame(at: 0.35).phase == .dropping)
            var unrelated = gesture
            unrelated.followSurface(moved.point, at: 4.16)
            precondition(unrelated.frame(at: 4.28) == burst)
            precondition(gesture.frame(at: 4.62).phase == .dropping)
            precondition(gesture.frame(at: 5).phase == .idle && gesture.frame(at: 5).point == b.point)
            gesture.send(.down, to: b.point, at: 6)
            gesture.expire(at: 22)
            precondition(!gesture.held)
            print("Codex hover, repeat press, hold, live drag, instant drop and reduced motion OK")
            for style: PawCodexPointerStyle? in [nil, .pet, .paw] {
                let options = PawPlugins.Options(codexPointer: style)
                let data = try! JSONEncoder().encode(options)
                precondition((try? JSONDecoder().decode(PawPlugins.Options.self, from: data)) == options)
            }
            print("Codex pointer preferences, display edges and independent targets OK")
#endif
            self.appState.onSetPawCursor?(true)
            precondition(self.pawCursorEnabled && self.desktopSettings().item(withTitle: PawL10n.tr("爪爪指针", "Paw cursor"))?.state == .on)
            self.togglePawCursor()
            precondition(!self.appState.pawCursorEnabled && self.desktopSettings().item(withTitle: PawL10n.tr("爪爪指针", "Paw cursor"))?.state == .off)
            print("Paw cursor defaults, assets, hotspots, settings and menu sync OK (43 native roles, animation strips, lossless restore)")
        }
    }
    private func testArtwork(_ pet:Pet) {
        let ctx=CGContext(data:nil,width:320,height:320,bitsPerComponent:8,bytesPerRow:1280,
                          space:CGColorSpace(name:CGColorSpace.sRGB)!,
                          bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        let rect=CGRect(x:0,y:0,width:320,height:320)
        let start=Portraits.firstInbetween
        var distinct=Set<Data>()
        for id in Array(0..<48)+Array(start..<(start+12)) {
            let image=Portraits.plainImage(pet:pet,cellID:id)
            precondition(image.width==320 && image.height==320)
            ctx.clear(rect)
            ctx.draw(image,in:rect)
            let pixels=Data(bytes:ctx.data!,count:320*1280)
            precondition(distinct.insert(pixels).inserted)
            if id>=start {
                let bottom=(0..<320).last { y in
                    (0..<320).contains { x in pixels[(y*320+x)*4+3]>128 }
                }
                precondition(bottom==301)
                let fit=PawWardrobeRenderer.anatomy(for:.builtin(pet),cell:id,mask:image,isDog:pet.dog)
                precondition(rect.contains(fit.eyeCenter) && rect.contains(fit.neckCenter))
            }
        }
    }
    private func testFetchTurn(_ pet:Pet) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {return}
        // Reverse the carrier mid-stride. The ball must cross the face with
        // the intermediate poses instead of jumping to the opposite cheek.
        let game=FetchGame(pets:[pet],positions:[CGPoint(x:430,y:380)],
                           visible:CGRect(x:0,y:0,width:1512,height:900),seed:97)
        var lastX:Double?,sawFront=false,delivered=false
        for i in 0..<360 {
            let u=max(0,min(1,(Double(i)/60-0.65)/0.095))
            let frame=game.sample(dt:1.0/60,cursor:CGPoint(x:550+150*u,y:390),zoom:0.76)
            let pose=frame.pets[0].pose
            if pose.carrier,let ball=frame.toy,ball.scaleFactor < (pet.dog ? 0.761:0.647) {
                if let x=lastX {precondition(abs(ball.position.x-x)<24)}
                lastX=ball.position.x
                if abs(pose.carryTurn ?? 7)<0.6 {sawFront=true}
            } else {lastX=nil}
            if sawFront && game.phase==0 {delivered=true}
        }
        precondition(sawFront && delivered)
    }
    private func testFrameOptions() {
        MainActor.assumeIsolated {
            let state=self.appState
            precondition(state.highFrameRate && !state.expandedMotion)
#if !PAW_LITE
            let wave = PawReaction.Gesture.custom(.highFive)
            precondition(wave.duration(tempo: 2) == 1.1)
            precondition(PhotoMotion.debugCellName(.bai, wave.pose(phase: 0.5, clock: 0)) == "wave")
            let turns = PawReaction.Gesture.custom(.init(name: "回头看", beats: [
                .init(frame: 49, ms: 200), .init(frame: 60, ms: 400, mirror: true)
            ]))
            precondition(PhotoMotion.debugCellName(.bai, turns.pose(phase: 0.2, clock: 0)) == "step01")
            let last = turns.pose(phase: 0.6, clock: 0)
            precondition(last.customBeat?.mirror == true && PhotoMotion.debugCellName(.bai, last) == "nearFront")
#endif
            let testID="PawExpansionCheck-"+UUID().uuidString
            let trial=UserDefaults(suiteName:testID)!
            trial.set(true,forKey:"liu60")
            Portraits.restoreExpansion(from:trial)
            precondition(Portraits.expandedMotion && trial.bool(forKey:"expandedMotion") && trial.object(forKey:"liu60")==nil)
            trial.set(false,forKey:"expandedMotion")
            trial.set(true,forKey:"liu60")
            Portraits.restoreExpansion(from:trial)
            precondition(!Portraits.expandedMotion && trial.object(forKey:"liu60")==nil)
            trial.removePersistentDomain(forName:testID)
            var timing=DesktopCadence()
            func checkRate(_ activity:DesktopCadence.Activity, _ expected:Double, ceiling:Double=120) {
                timing.update(at:1,activity:activity,ceiling:ceiling,displayTick:false,highFrameRate:self.highFrameRate)
                precondition(timing.rate == expected)
            }
            checkRate(.fast,120)
            checkRate(.fast,60,ceiling:60)
            checkRate(.fast,120)
            let paints=(0..<120).filter { timing.shouldPaint(at:1 + Double($0)/120) }
            precondition(paints.count==60)
            state.onSetHighFrameRate?(false)
            checkRate(.fast,60)
            checkRate(.still,30)
            checkRate(.asleep,12)
            state.onSetExpandedMotion?(true)
            precondition(state.expandedMotion && !state.highFrameRate)
            for pet in Pet.allCases {
                precondition(Portraits.isExpanded(pet,custom:nil))
                self.testArtwork(pet)
                self.testFetchTurn(pet)
            }
            let menu=self.desktopSettings()
            func select(_ title:String, _ expected:NSControl.StateValue) {
                let index=menu.indexOfItem(withTitle:title)
                precondition(index>=0 && menu.item(at:index)?.state==expected)
                menu.performActionForItem(at:index)
            }
            select(PawL10n.tr("高帧率跟随", "High refresh rate"),.off)
            precondition(state.highFrameRate && state.expandedMotion)
            checkRate(.fast,120)
            for expanded in [true,false] {
                if !expanded {select(PawL10n.tr("动作扩帧", "Extra poses"),.on)}
                precondition(state.expandedMotion == expanded)
                for pet in Pet.allCases {
                    for run in [0.0,1.0] {
                        let cells=(0..<8).map { n in
                            PhotoMotion.debugCellName(pet,Pose(walk:1,stride:(Double(n)+0.5) * .pi/4,run:run))
                        }
                        precondition(Set(cells).count == (expanded ? 8:4))
                    }
                }
            }
            print("60/120 Hz tracking, 60 FPS painting, idle rates, 48/60 artwork and menu sync OK")
        }
    }
    @MainActor private func testLanguage() {
        // --check uses a fresh defaults suite, just like a first launch.
        precondition(appState.language == .system && PawL10n.preference == .system)
        prefs.set("unknown", forKey: PawL10n.storageKey)
        precondition(PawL10n.preference == .system)
        prefs.removeObject(forKey: PawL10n.storageKey)
        let draft = PawStickerDraft(member: .builtin(.bai))
        draft.editCaption("My caption")
        draft.select(1)
        draft.editCaption("")
        for selected in [PawLanguage.zhHans, .en, .system] {
            appState.setLanguage(selected)
            precondition(appState.language == selected && PawL10n.preference == selected)
            draft.refreshLanguage()
            precondition(draft.featured.count == 18 && draft.featured[0].caption == "My caption" && draft.featured[1].caption.isEmpty)
            precondition(draft.featured[2].caption == PawL10n.tr("在敲了", "Typing…"))
            precondition(draft.featured.allSatisfy { $0.caption.count <= 12 })
            let sample = PawStickerComposer.local("Wave, then a shy kiss, pink background, caption ‘Miss you’")
            guard let sample, case .scene(let scene) = sample.art else { preconditionFailure("Missing sticker example") }
            precondition(sample.caption == "Miss you" && scene.beats.map(\.move) == [.wave, .kiss] && scene.palette == .pink)
            precondition(PawStickerScene.Move.wave.rawValue == "挥爪" && PawStickerScene.label("挥爪") == PawL10n.tr("挥爪", "Wave"))
            let serialized = try! JSONEncoder().encode(scene)
            precondition((try? JSONDecoder().decode(PawStickerScene.self, from: serialized)) == scene)
        }
        print("System language default, saved choices, sticker ideas, localized labels and custom captions OK")
    }

    @MainActor private func testPhotoRoster() {
        precondition(smoke && PetRecord.testing && PetRecord.list().isEmpty)
        let original = activeRoster
        defer { applyRoster(original, persist: false, animateShift: false) }
        do {
            let record = PetRecord(id: UUID().uuidString.lowercased(), name: "Demo", dog: false)
            let member = RosterMember.custom(id: record.id)
            let sheets = try Atlas.suffixes.map { suffix in
                let url = Bundle.main.url(forResource: "fan" + suffix, withExtension: "png", subdirectory: "Portraits")!
                return try Data(contentsOf: url)
            }
            try record.install(sheets)
            appState.refreshRecords()
            applyRoster(ActiveRoster(members: [member]), persist: false)
            guard let photo = PhotoPet.current else { preconditionFailure("Missing desktop photo pet") }
            precondition(photo.record == record && photo.frames.count == 48 && !photo.hasInbetweens)
            guard let artwork = PawActionArtwork(member: member, photo: photo) else { preconditionFailure("Missing photo frames") }
            precondition(artwork.poses == Array(PawCustomAction.poses.prefix(48)))
            let wave = PawL10n.tr("挥爪", "Wave")
            precondition(artwork.poses[3] == wave && artwork.poses[8] == PawL10n.tr("左爪打字", "Type left"))
            precondition(PawCustomAction.prompt(poses: artwork.poses).contains("4 " + wave))
            precondition(PawCustomAction.highFive.beats[2].label(in: artwork.poses) == wave)
            precondition(PawPortraitSource(member: member, custom: photo) != nil)
            let renamed = try record.renamed("Renamed")
            appState.profileChanged(record.id)
            precondition(PhotoPet.current?.record == renamed && activeRoster.members == [member])
            applyRoster(original, persist: false)
            precondition(PhotoPet.current == nil)
            applyRoster(ActiveRoster(members: [member]), persist: false)
            precondition(PhotoPet.current?.record == renamed)
            // Simulate removing only our fixture in --check's temporary library.
            try FileManager.default.removeItem(at: renamed.checkedFolder())
            appState.profileChanged(record.id)
            precondition(PhotoPet.current == nil && activeRoster.members == [.builtin(.bai)])
            precondition(appState.customRecords.isEmpty && PetRecord.list().isEmpty)
        } catch { preconditionFailure("Photo roster failed: \(error)") }
        print("Desktop photo pet, sharing, rename, reload and removal OK")
    }

    @MainActor private func testPetLinks() async throws {
        precondition(smoke && PetRecord.testing)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        let suite = "LinkCheck-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        let member = RosterMember.builtin(.liu)
        let original = appState.wardrobe(for: member)
        defer {
            PawWardrobeStore.shared.set(original, for: member)
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder)
        }
        let offline = PawPages { _, _, _ in preconditionFailure("Unexpected network operation in local link test") }
        var prompt: PawLinkApproval?
        let links = PawPetLinks(defaults: defaults, pages: offline) { approval in
            prompt = approval
            return NSPanel(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
        }
        links.start(state: appState)
        func wait(_ condition: () -> Bool) async throws {
            for _ in 0..<300 {
                if condition() { return }
                if let error = links.issues.values.first { preconditionFailure(error) }
                try await Task.sleep(for: .milliseconds(50))
            }
            preconditionFailure("Pet link timed out")
        }
        let request = links.handle(.init(pet: "66", target: "Demo", project: folder.path))
        precondition(request.status == "awaitingApproval" && request.url == nil && links.records.isEmpty)
        precondition(links.handle(.init(ticket: request.ticket, cancel: true)).status == "cancelled")
        let page = folder.appendingPathComponent("demo.html")
        try "<!doctype html><body></body>".write(to: page, atomically: true, encoding: .utf8)
        try links.connectProject(member, at: folder, page: page)
        try await wait { links.records.first?.revision != nil && links.working.isEmpty }
        let first = links.records[0]
        precondition(first.folder != nil && first.memberID == member.id)
        let html = try String(contentsOf: page, encoding: .utf8)
        precondition(html.contains(first.id + "/paw.js"))
        try PawActionFrames.save([.highFive], owner: member.id, defaults: defaults)
        try await wait { links.records[0].revision != first.revision }
        let animated = links.records[0]
        PawWardrobeStore.shared.set(PetWardrobe(hat: .beret), for: member)
        appState.wardrobeRevision &+= 1
        try await wait { links.records[0].revision != animated.revision }
        let dressed = links.records[0]
        precondition(dressed.id == first.id && dressed.webView == first.webView)
        let again = links.handle(.init(pet: "liu", target: "Demo", project: folder.path))
        try await wait { prompt != nil }
        precondition(again.ticket != nil && prompt?.name == "66" && prompt?.destination == first.destination)
        prompt?.respond(true)
        try await wait { links.handle(.init(ticket: again.ticket)).status == "connected" }
        let receipt = links.handle(.init(ticket: again.ticket))
        precondition(receipt.ticket == nil && receipt.script == first.script && receipt.webView == first.webView)
        precondition(links.records.count == 1 && links.records[0].revision == dressed.revision)
        links.cancelRequests()
        precondition(links.handle(.init(ticket: again.ticket)).status == "expired")
        links.pause(dressed)
        try PawActionFrames.save([], owner: member.id, defaults: defaults)
        let restored = PawPetLinks(defaults: defaults, pages: offline)
        restored.start(state: appState)
        precondition(restored.records[0].paused && restored.records[0].revision == dressed.revision)
        restored.retry(restored.records[0])
        try await wait { restored.records[0].revision != dressed.revision }
        precondition(restored.records[0].id == first.id)
        restored.withdraw(restored.records[0])
        try await wait { restored.records.isEmpty }
        let marker = try String(contentsOf: first.folder!.appendingPathComponent("version.json"), encoding: .utf8)
        precondition(marker.contains("revoked"))
        print("66 live project link, approval cancellation, action and outfit sync, restart and withdrawal OK")
        // A personal profile can be off stage, renamed and removed without another
        // pet taking over its link. Use only the temporary library created by --check.
        let record = PetRecord(id: UUID().uuidString.lowercased(), name: "Demo", dog: false)
        let personal = RosterMember.custom(id: record.id)
        try record.install(Atlas.suffixes.map { suffix in
            try Data(contentsOf: Bundle.main.url(forResource: "fan" + suffix, withExtension: "png", subdirectory: "Portraits")!)
        })
        appState.refreshRecords()
        try restored.connectProject(personal, at: folder)
        try await wait { restored.records.first?.revision != nil }
        let existing = restored.records[0]
        precondition(existing.id != first.id && existing.memberID == personal.id)
        let updated = try record.renamed("Pudding")
        appState.profileChanged(record.id)
        try await wait { restored.records[0].revision != existing.revision }
        let embedded = try String(contentsOf: existing.folder!.appendingPathComponent("paw.js"), encoding: .utf8)
        precondition(restored.records[0].id == existing.id && embedded.contains("Pudding") && !embedded.contains(record.id))
        try FileManager.default.removeItem(at: updated.checkedFolder())
        appState.profileChanged(record.id)
        precondition(restored.records[0].paused && restored.missing(existing))
        precondition(restored.displayName(restored.records[0]) == "Pudding")
        precondition(restored.records[0].destinationLabel == existing.folder!.path)
        restored.withdraw(existing)
        try await wait { restored.records.isEmpty }
        print("Off-stage personal pet, stable link through rename and safe profile removal OK")
        try await testPublicWithdrawal(defaults)
    }

    @MainActor private func testPublicWithdrawal(_ defaults: UserDefaults) async throws {
        var link = PawLinkRecord(memberID: "custom-" + UUID().uuidString, destination: .pages("owner"))
        let id = link.id, root = "repos/owner/" + link.id
        let url = "https://owner.github.io/\(id)/"
        link.repositoryID = 42
        link.pagesURL = url
        link.pagesCommit = "original"
        link.deployedCommit = "original"
        link.paused = true
        var old = PawLinkRecord(memberID: "custom-" + UUID().uuidString, destination: .project("/tmp/example"))
        old.paused = true
        old.lastName = "Pudding"
        defaults.set(try JSONEncoder().encode([link, old]), forKey: "paw.links.v1")
        func fixture(_ status: String, live: Bool) -> PawPetLinks {
            var pages = PawPages { method, path, body in
                switch (method, path) {
                case ("GET", "user"):
                    if status == "offline" { throw PawLinkError.remote }
                    return ["login": "owner"]
                case ("GET", root): return ["id": 42, "full_name": "owner/\(id)", "has_pages": true,
                                            "private": false, "default_branch": "main"]
                case ("GET", root + "/pages"): return ["html_url": url, "source": ["branch": "main", "path": "/"]]
                case ("GET", root + "/git/ref/heads/main"): return ["object": ["sha": "original"]]
                case ("GET", root + "/git/commits/original"): return ["tree": ["sha": "old"]]
                case ("GET", root + "/git/trees/old"): return ["tree": [], "truncated": false]
                case ("POST", root + "/git/trees"):
                    let files = body?["tree"] as! [[String: String]]
                    let marker = files.first { $0["path"] == "version.json" }?["content"]
                    precondition(marker?.contains("revoked") == true, "Retry republished the pet")
                    return ["sha": "blank"]
                case ("POST", root + "/git/commits"): return ["sha": "withdrawn"]
                case ("PATCH", root + "/git/refs/heads/main"): return [:]
                case ("GET", root + "/pages/builds/latest"): return ["commit": "withdrawn", "status": status]
                default: preconditionFailure("Unexpected Pages request")
                }
            }
            pages.readMarker = { address in
                precondition(address.absoluteString == url + "version.json" && status == "built")
                return live ? PawLinkPackage.withdrawn(id: id).files["version.json"]! : Data("{}".utf8)
            }
            let store = PawPetLinks(defaults: defaults, pages: pages, buildDelays: [.milliseconds(5)])
            store.start(state: appState)
            return store
        }
        func settled(_ store: PawPetLinks) async throws {
            for _ in 0..<200 {
                if store.records.isEmpty || store.issues[id] != nil { return }
                try await Task.sleep(for: .milliseconds(10))
            }
            preconditionFailure("Withdrawal did not settle")
        }
        let offline = fixture("offline", live: false)
        precondition(offline.displayName(link) == PawL10n.tr("已移除的伙伴", "Removed pet"))
        precondition(offline.displayName(old) == "Pudding" && old.destinationLabel != link.destinationLabel)
        precondition(link.destinationLabel == url && offline.records == [link, old])
        offline.withdraw(link)
        try await settled(offline)
        precondition(offline.records.first?.withdrawal == .requested && offline.records.last == old)
        let failed = fixture("errored", live: false)
        precondition(failed.issues[id] != nil && failed.records.last == old)
        failed.forget(old)
        failed.retry(link)
        try await settled(failed)
        precondition(failed.records.first?.withdrawal == .submitted && failed.issues[id] != nil)
        let stale = fixture("built", live: false)
        try await settled(stale)
        precondition(stale.records.first?.paused == true && stale.issues[id] != nil)
        stale.retry(link)
        try await settled(stale)
        precondition(stale.records.first?.paused == true && stale.issues[id] != nil)
        let verified = fixture("built", live: true)
        try await settled(verified)
        precondition(verified.records.isEmpty && verified.issues.isEmpty && verified.notice != nil)
        precondition(fixture("built", live: true).records.isEmpty)
        print("Offline Pages withdrawal, distinct pets, connection loss, failed build, stale site, retry and relaunch OK")
    }

    func test(){
        MainActor.assumeIsolated {
            self.testLanguage()
            self.testPhotoRoster()
        }
        testPawCursor()
        testFrameOptions()
        let originalMode=mode
        precondition(Portraits.available)
        precondition(Portraits.sleepingBai != nil && Portraits.sideSleepingBai != nil)
        precondition(PetRecord.list().isEmpty && PhotoPet.custom(for: .bai) == nil)
        for sheet in [Portraits.frames,Portraits.extra,Portraits.hunt,Portraits.flow] {
            precondition(sheet.count==Pet.allCases.count)
            for row in sheet {
                precondition(row.count==12 && row.allSatisfy { $0.width==320 && $0.height==320 })
            }
        }
        if let area=NSScreen.main?.frame {
            let targets=[CGPoint(x:area.minX+1,y:area.maxY-1),CGPoint(x:area.maxX-1,y:area.minY+1),
                         CGPoint(x:area.midX,y:area.midY)]
            choose(cast:0)
            for point in targets {
                let time=now()
                hunt(.init(point:point,time:time,count:1,button:0),in:area,at:time)
                let h=pursuit!, stage=h.sample(0)
                precondition(h.impact==0 && h.button==0)
                presentPets(stage)
                let mark=stage.last!, b=buddies[mark.pet.rawValue]
                let toe=PawHunt.contact(mark.pet,cell:mark.pose.huntCell,side:mark.pose.huntSide)
                let bounds=b.spriteFrame, scale=b.sprite.factor
                precondition(hypot(bounds.midX+toe.x*scale-point.x,bounds.midY-toe.y*scale-point.y)<0.8)
                precondition(b.panel.ignoresMouseEvents && mark.pose.huntFlash>0)
                b.sprite.displayIfNeeded()
            }
            endHunt()
            print("Panel placement (upper left, lower right, centre) and click passthrough OK")
        }
        for selection in [0,1,2,3,originalMode] {
            menuNeedsUpdate(menu)
            let entry=menu.items.first{$0.action == #selector(selectPet(_:)) && $0.tag==selection}!
            selectPet(entry)
            let cast=active.map{$0.sprite.pet}
            precondition(cast == (selection==0 ? Pet.allCases:[Pet.allCases[selection-1]]))
            menuNeedsUpdate(menu)
            precondition(menu.items.first{$0.action == #selector(selectPet(_:)) && $0.state == .on}?.tag==selection)
            precondition(menu.item(withTitle:PawL10n.tr("桌面互动", "Pet actions"))?.submenu?.items.count==PhotoActivity.allCases.count)
            for b in active {b.sprite.displayIfNeeded()}
        }
        menuNeedsUpdate(menu)
        precondition(menu.items.allSatisfy { !$0.title.contains("订单") && !$0.title.contains("照片") && !$0.title.contains("档案") })
        precondition(menu.item(withTitle:PawL10n.tr("宠物叫声…", "Pet sounds…")) != nil)
        MainActor.assumeIsolated {
            let actions = NSMenu()
            self.addAIItems(to: actions)
            precondition(actions.items.contains { $0.title.contains(PawL10n.tr("AI 互联", "AI Hub")) })
            precondition(self.appState.bridgeHub === self.bridgeHub && !self.bridgeHub.settings.enabled)
            precondition(SettingsTab.allCases == [.desktop, .ai, .plugins, .maker])
            precondition(PawAgentSetup.Host.allCases.contains(.dsh))
            precondition(PawBridgePaths.bundledDshPluginURL != nil)
        }
        print("Free AI hub, plugins and opt-in connection OK")
        print("144 portrait frames + 36 extra poses for all three, trio selection and clean menu OK")
        choose(cast:originalMode)
        for action in PhotoActivity.allCases {
            playPhoto(action.rawValue)
            photoStart=now()-action.duration*photoTiming*0.52
            frame()
            precondition(active.allSatisfy{$0.sprite.pose.photoAction==action.rawValue})
            for b in active {b.sprite.displayIfNeeded()}
        }
        toggleBubbles()
        precondition(bubbles != nil && mousePlay != nil)
        if let area=NSScreen.main?.visibleFrame {
            playFrame(lastMove+0.04,0.04,CGPoint(x:area.midX,y:area.midY),area,false)
            precondition(toyPanel.ignoresMouseEvents && toySprite.bubbles != nil)
            toySprite.displayIfNeeded()
        }
        togglePlay()
        precondition(mousePlay != nil && bubbles==nil && toySprite.bubbles==nil)
        toggleFetch()
        precondition(mousePlay==nil && throwing)
        endPlay()
        print("Photo interactions and toy handoff OK")
        MainActor.assumeIsolated {
            let beforePets = self.deskTime.today.pets
            let beforeSnacks = self.deskTime.today.snacks
            self.playPhoto(PhotoActivity.petting.rawValue)
            self.playPhoto(PhotoActivity.snack.rawValue)
            precondition(self.deskTime.today.pets == beforePets + 1)
            precondition(self.deskTime.today.snacks == beforeSnacks + 1)

            self.deskTime.startFocus(minutes:25)
            precondition(self.deskTime.isFocusing)
            self.frame()
            self.deskTime.endFocus()
            precondition(!self.deskTime.isFocusing)

            let houseWin = PawHouseWindowController(state:self.appState)
            houseWin.window.contentView?.layoutSubtreeIfNeeded()
            for tab in PawTab.allCases {
                self.appState.selectedTab = tab
                houseWin.window.contentView?.layoutSubtreeIfNeeded()
            }
            self.appState.selectedTab = .settings
            for page in SettingsTab.allCases {
                self.appState.settingsTab = page
                houseWin.window.contentView?.layoutSubtreeIfNeeded()
            }
            self.appState.settingsTab = .desktop
            self.syncAppState()
            self.appState.startMeadowDemo()
            guard let prompt = self.appState.meadowNote?.question, let choice = prompt.actions.first else {
                preconditionFailure("Missing offline question")
            }
            precondition(self.appState.reply(prompt, choice: choice))
            precondition(self.appState.meadowNote?.question == nil && !self.bridgeHub.isRunning)
            self.appState.endMeadowDemo()
            precondition((try? PawPlugin.bundledCodex())?.isCodex == true)
            for name in ["writer", "notes", "terminal", "preview", "finder", "reminders"] {
                guard let url = Bundle.main.url(forResource: name, withExtension: "pawplugin", subdirectory: "Integrations/plugins"),
                      (try? PawPlugin.read(url)) != nil else { preconditionFailure("Invalid bundled plugin: \(name)") }
            }
            print("Offline reply, settings pages and 7 bundled plugins OK")
            let pop = MenuBarPopoverController(state:self.appState)
            precondition(!pop.isShown)
            self.applyRoster(.trio, persist:false)

            let testArea = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
            let outSpec = ShiftActorSpec(member: .builtin(.bai), slot: .bai, custom: nil, name: "小白", isDog: true, voicePet: VoicePet.trio[0])
            let inSpec = ShiftActorSpec(member: .builtin(.fan), slot: .fan, custom: nil, name: "饭团", isDog: false, voicePet: VoicePet.trio[2])
            for scenario in ShiftScenario.allCases {
                let s = ShiftChangeSession(outgoing: outSpec, incoming: inSpec, scenario: scenario,
                                           deskSpot: CGPoint(x: testArea.midX, y: testArea.midY),
                                           screenRect: testArea, finalSide: 1, zoom: self.zoom, startTime: 100.0)
                var sawVoiceCue = false
                var sawBubble = false
                for step in 0...12 {
                    let t = 100.0 + s.duration * Double(step) / 12.0 + (step == 12 ? 0.01 : 0)
                    if !s.consumeVoiceCues(at: t).isEmpty { sawVoiceCue = true }
                    let f = s.sample(at: t)
                    if f.incoming.visual.bubbleText != nil || f.outgoing.visual.bubbleText != nil { sawBubble = true }
                    self.shiftOutBuddy.sprite.overridePet = outSpec.slot
                    self.shiftOutBuddy.sprite.forceBuiltin = true
                    self.shiftOutBuddy.sprite.pose = f.outgoing.pose
                    self.shiftOutBuddy.sprite.shiftVisual = f.outgoing.visual
                    self.shiftOutBuddy.sprite.displayIfNeeded()
                    self.shiftInBuddy.sprite.overridePet = inSpec.slot
                    self.shiftInBuddy.sprite.forceBuiltin = true
                    self.shiftInBuddy.sprite.pose = f.incoming.pose
                    self.shiftInBuddy.sprite.shiftVisual = f.incoming.visual
                    self.shiftInBuddy.sprite.displayIfNeeded()
                    if step == 12 { precondition(f.finished) }
                }
                precondition(sawVoiceCue && sawBubble)
            }
            self.shiftOutBuddy.sprite.shiftVisual = nil
            self.shiftInBuddy.sprite.shiftVisual = nil
            self.setShiftStyle(.bicker)
            precondition(self.appState.shiftStyle == .bicker)
            self.applyRoster(.trio, persist: false)
            self.setShiftAutoMinutes(30)
            precondition(self.appState.shiftAutoMinutes == 30 && self.appState.shiftNextText.isEmpty)
            self.applyRoster(ActiveRoster(members: [.builtin(.bai)]), persist: false)
            precondition(!self.appState.shiftNextText.isEmpty)
            self.setShiftAutoMinutes(0)
            self.setShiftStyle(.random)
            self.shiftToNext()
            precondition(self.activeRoster.members.count == 1 && self.activeRoster.members[0] != .builtin(.bai))
            self.applyRoster(.trio, persist: false)

            let testDock = PawPlayDockController()
            testDock.sync(activeToy: .bubbles, screen: testArea)
            testDock.hide()
            let testQuick = PawQuickPlayController()
            precondition(!testQuick.isVisible)

            let sampleLook = PetWardrobe(hat: .beret, eyewear: .roundGold, neck: .plaidScarf, outfit: .knitSweater)
            self.appState.updateWardrobe(sampleLook, for: .builtin(.bai))
            precondition(PawWardrobeStore.shared.wardrobe(for: .builtin(.bai)) == sampleLook)
            for pet in Pet.allCases {
                for cellID in [0, 3, 4, 8, 10, 11] {
                    let img = Portraits.plainImage(pet: pet, cellID: cellID)
                    let a = PetAnatomyCache.shared.anatomy(cacheKey: "check-\(pet.rawValue)-\(cellID)", image: img, cellID: cellID, isDog: pet.dog)
                    precondition(a.headWidth >= 40 && a.neckWidth >= 28 && a.torsoRect.width >= 30 && a.torsoRect.height >= 30)
                }
            }
            self.buddies[0].sprite.displayIfNeeded()
            let theme = OOTDTheme.forToday()
            let eval = RunwayResult.evaluate(wardrobe: sampleLook, theme: theme, petName: "小白")
            precondition((50...100).contains(eval.score) && !eval.comment.isEmpty)
            self.appState.updateWardrobe(.empty, for: .builtin(.bai))
            precondition(PawWardrobeStore.shared.wardrobe(for: .builtin(.bai)).isEmpty)
        }
        print("Trio roster, Wardrobe, ShiftChange (3 scenarios), PawHouseWindow, Popover and focus OK")
        menuNeedsUpdate(menu)
        let defaults=VoicePet.trio.compactMap(voices.original)
        let durations=defaults.compactMap{NSSound(data:$0)?.duration}
        precondition(Set(defaults).count==3 && durations.count==3 && durations.allSatisfy{(0.05...2.5).contains($0)})
        precondition(active.allSatisfy{$0.panel.isVisible && $0.panel.ignoresMouseEvents})
        hello()
        DispatchQueue.main.asyncAfter(deadline:.now()+0.34){
            self.togglePause()
            precondition(self.buddies.allSatisfy{!$0.panel.isVisible})
            self.togglePause()
            print("mouse passthrough, greeting and pause/resume OK",self.active.map{$0.panel.frame.origin})
            Task { @MainActor in
                do { try await self.testPetLinks() }
                catch { preconditionFailure("Pet link check failed: \(error)") }
                NSApp.terminate(nil)
            }
        }
    }
}
