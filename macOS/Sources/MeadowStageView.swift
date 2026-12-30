import AppKit
import SwiftUI

enum MeadowBaseAction: Int, CaseIterable, Identifiable {
    case idle, walk, tap, flip, typing, nap, voice
    var id: Int { rawValue }
    var title: String { ["待机", "奔跑", "拍爪", "翻滚", "打字", "睡觉", "叫声"][rawValue] }
    var icon: String {
        ["pawprint.fill", "wind", "hand.tap.fill", "arrow.triangle.2.circlepath",
         "keyboard.fill", "moon.zzz.fill", "speaker.wave.2.fill"][rawValue]
    }

    func pose(_ pet: Pet, age: Double, multi: Bool, voiceLength: Double = 0.82) -> Pose {
        func ease(_ x: Double) -> Double {
            let v = max(0, min(x, 1))
            return v * v * (3 - 2 * v)
        }
        let i = Double(pet.rawValue)
        let t = max(0, age - (multi ? 0.09 * i : 0))
        let dir = pet.dog ? 1.0 : -1.0
        var p = Pose(t: age + 1.1 + i * 0.93, heading: dir * 0.55)
        switch self {
        case .idle, .tap:
            p.look = 0.095 * sin(p.t * 1.4)
            p.heading += 0.16 * sin(p.t * 1.3)
        case .walk:
            p.walk = 1
            p.heading = 1.17
            p.run = 0.68
            p.stride = t * (pet.dog ? 10.2 : 11.8) * (0.76 + 0.78 * p.run)
        case .flip:
            p.flip = ease(t.truncatingRemainder(dividingBy: 1.72) / 0.77)
        case .typing:
            p.heading = 0
            p.typing = ease(t / 0.23)
            let u = max(0, t - 0.23).truncatingRemainder(dividingBy: 0.42)
            func strike(_ v: Double) -> Double {
                ease(v / 0.086) - 1.17 * ease((v - 0.09) / 0.071) + 0.17 * ease((v - 0.161) / 0.085)
            }
            p.pawL = strike(u)
            p.pawR = strike(u - 0.21)
            p.keySide = u < 0.21 ? -1 : 1
        case .nap:
            p.nap = max(0.002, ease(t / 0.72))
            p.heading = dir * (0.55 + p.nap * 0.48)
        case .voice:
            let u = age
            p.call = ease(u / 0.09) * ease((voiceLength - u) / 0.18)
            p.both = true
            p.tap = ease(u / 0.112) * (1 - ease((u - 0.18) / 0.26))
        }
        return p
    }
}

/// 60fps CoreGraphics meadow backdrop + multi-pet interactive stage hosted cleanly inside SwiftUI.
/// The overlay alone observes the visible pet's pose. Avoid refreshing the
/// whole meadow or moving a control under the pointer for a breath or blink.
@MainActor final class MeadowThoughtAnchor: ObservableObject {
    @Published private(set) var crown: CGPoint?
    var pinned = false

    func track(_ point: CGPoint) {
        guard !pinned else { return }
        if let crown, hypot(point.x - crown.x, point.y - crown.y) < 2 { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.pinned else { return }
            self.crown = point
        }
    }
}

final class MeadowStageHost: NSView {
    private static let dayImage = NSImage(named: "Day")
    private static let nightImage = NSImage(named: "Night")
    private static let fireflyHalo = NSGradient(colors: [
        C.white,
        rgb(0xffef85).withAlphaComponent(0.85),
        rgb(0xffdb38).withAlphaComponent(0)
    ])!

    private struct Placement {
        var x, foot, size: Double
        var velocity = CGPoint.zero
    }

    var pets: [Pet] = [.bai, .liu, .fan]
    var skyMode: StageSkyMode = .auto
    var focusCalm: Bool = false
    var forceBuiltin: Bool = false
    var previewWardrobe: PetWardrobe? = nil
    var overrideCustomPet: PhotoPet? = nil
    var topSafeInset: CGFloat = 0
    var bottomSafeInset: CGFloat = 0
    var clipRadius: CGFloat = 20
    var action: MeadowBaseAction = .idle
    var photoActivity: PhotoActivity? = nil
    var autoplay: Bool = false
    var voiceLength: Double = 0.82
    var callingPet: Pet? = nil
    private var reaction: PawReaction?
    private var previewKeys: KeyMotion?
    weak var thoughtAnchor: MeadowThoughtAnchor?
    var thoughtPet: Pet?
    private func showsThought(for pet: Pet) -> Bool {
        thoughtAnchor != nil && pet == (thoughtPet ?? pets.first)
    }
    var onDropPhotos: (([URL]) -> Void)?
    var onTapFirefly: (() -> Void)?
    var onAutoplayStep: ((MeadowBaseAction, PhotoActivity?) -> Void)?

    private let clock = PetClock()
    private var transitions = Pet.allCases.map { _ in PhotoTransition() }
    private var displayed: [Pet: Placement] = [:]
    private var entrance: [Pet: Placement] = [:]
    private var entranceTime = 0.0
    private var dusk = 0.0
    private var initialDusk = 0.0
    private var start = ProcessInfo.processInfo.systemUptime
    private var tempo = PhotoTempo.current.factor
    private var hunt: PawHunt?
    private var serial = 0
    private var pressedButton = 0
    private var draggingPhotos = false { didSet { if oldValue != draggingPhotos { needsDisplay = true } } }

    private var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    private var logicalSize: CGSize {
        let z = max(0.01, min(bounds.width / 424, bounds.height / 337))
        return CGSize(width: bounds.width / z, height: bounds.height / z)
    }
    private var worldScale: CGFloat {
        max(0.01, min(bounds.width / 424, bounds.height / 337))
    }
    private var spread: Double { min(1.28, Double(logicalSize.width) / 436) }
    private var huntArea: CGRect {
        let world = logicalSize
        // Keep the route inside the upper speech card and the row of buttons
        // above the console. Small preview panes have neither overlay.
        let top = (topSafeInset > 0 ? topSafeInset + 18 : 0) / worldScale
        let bottom = (bottomSafeInset > 0 ? bottomSafeInset + 34 : 0) / worldScale
        return CGRect(x: 0, y: bottom, width: world.width, height: max(120, world.height - bottom - top))
    }
    private var huntZoom: Double {
        let base = pets.count > 1 ? 0.92 : (1.36 / max(0.5, pets.first?.ratio ?? 1))
        let largest = pets.map(\.ratio).max() ?? 1
        let capacity = pets.count > 3 ? sqrt(huntArea.width * huntArea.height / Double(pets.count)) / (126 * largest) : .infinity
        return min(base * min(1.13, spread), huntArea.height / (146 * largest), capacity)
    }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    // A click on the grass should still land when returning from the agent.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError() }
    deinit { clock.stop() }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { startClock() } else { clock.stop() }
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    // MARK: - Drag and Drop Photos

    // MARK: - Interactive Firefly Pounce
    override func mouseDown(with event: NSEvent) {
        reaction = nil
        previewKeys = nil
        let local = convert(event.locationInWindow, from: nil)
        let s = worldScale
        let worldPt = CGPoint(x: local.x / s, y: (bounds.height - local.y) / s)
        pressedButton = event.buttonNumber
        autoplay = false
        photoActivity = nil
        action = .tap
        restart(at: worldPt, count: max(1, event.clickCount))
        onTapFirefly?()
    }

    func configure(pets newPets: [Pet], sky: StageSkyMode, focusCalm: Bool, revision: Int, forceBuiltin: Bool = false, overrideCustomPet: PhotoPet? = nil, topSafeInset: CGFloat = 0, bottomSafeInset: CGFloat = 0, clipRadius: CGFloat = 20) {
        let castChanged = newPets != pets || self.forceBuiltin != forceBuiltin || self.overrideCustomPet?.record.id != overrideCustomPet?.record.id
        pets = newPets.isEmpty ? [.bai] : newPets
        skyMode = sky
        self.focusCalm = focusCalm
        self.forceBuiltin = forceBuiltin
        self.overrideCustomPet = overrideCustomPet
        self.topSafeInset = topSafeInset
        self.bottomSafeInset = bottomSafeInset
        self.clipRadius = clipRadius
        if castChanged {
            let required = (pets.map(\.rawValue).max() ?? 0) + 1
            while transitions.count < required { transitions.append(PhotoTransition()) }
            if transitions.count > required { transitions.removeLast(transitions.count - required) }
            restart(resetCast: true)
        } else {
            needsDisplay = true
        }
        startClock()
    }

    func play(photo: PhotoActivity) {
        reaction = nil
        autoplay = false
        action = .idle
        photoActivity = photo
        restart()
    }

    func play(base: MeadowBaseAction, voiceDuration: Double = 0.82, caller: Pet? = nil) {
        reaction = nil
        autoplay = false
        photoActivity = nil
        action = base
        voiceLength = voiceDuration
        callingPet = caller
        restart()
    }

    func previewKeyBeat() {
        guard !reduced && !focusCalm else { return }
        reaction = nil
        if previewKeys == nil { previewKeys = KeyMotion() }
        previewKeys?.hit(ProcessInfo.processInfo.systemUptime)
    }

    func react(_ mood: PawMood, target: Pet? = nil, preview: PawReaction.Gesture? = nil) {
        reaction = nil
        previewKeys = nil
        guard !reduced, !focusCalm, let pet = target ?? pets.first, pets.contains(pet),
              let gesture = preview ?? PawReaction.Gesture(mood: mood) else { return }
        let now = ProcessInfo.processInfo.systemUptime
        reaction = PawReaction(pet: pet, gesture: gesture, start: now, duration: gesture.duration(tempo: tempo))
    }

    func setAutoplay(_ enabled: Bool) {
        autoplay = enabled
        if enabled {
            advanceReel()
            restart()
        } else {
            photoActivity = nil
            action = .idle
            restart()
        }
    }

    private func advanceReel() {
        let total = MeadowBaseAction.allCases.count + PhotoActivity.allCases.count
        let currentIndex: Int = {
            if let photoActivity { return MeadowBaseAction.allCases.count + photoActivity.rawValue - 1 }
            return action.rawValue
        }()
        let next = (currentIndex + 1) % total
        if next < MeadowBaseAction.allCases.count {
            action = MeadowBaseAction(rawValue: next) ?? .idle
            photoActivity = nil
        } else {
            action = .idle
            photoActivity = PhotoActivity(rawValue: next - MeadowBaseAction.allCases.count + 1)
        }
        onAutoplayStep?(action, photoActivity)
    }

    private var cycleDuration: Double {
        if action == .voice { return max(1.8, voiceLength + 0.2) }
        if let photoActivity { return (photoActivity.duration + 0.64) * tempo }
        if let hunt { return max(1.65 * tempo, hunt.duration + 0.25) }
        return [2.45, 2.5, 1.65, 1.65, 2.4, 2.7, 1.8][action.rawValue] * tempo
    }

    /// Rule 6 ("Keep each night together"): Smooth continuous twilight ramp across sunset/sunrise
    /// instead of a binary jump at 19:00 / 06:00.
    private var targetDusk: Double {
        if action == .nap || focusCalm { return 0.72 }
        switch skyMode {
        case .day: return 0.0
        case .night: return 1.0
        case .auto:
            let comps = Calendar.current.dateComponents([.hour, .minute], from: Date())
            let h = Double(comps.hour ?? 12) + Double(comps.minute ?? 0) / 60.0
            if h >= 19.5 || h < 5.5 { return 0.94 }
            if h >= 17.5 { return 0.94 * ease((h - 17.5) / 2.0) }
            if h < 7.5 { return 0.94 * (1.0 - ease((h - 5.5) / 2.0)) }
            return 0.0
        }
    }

    func restart(at point: CGPoint? = nil, count: Int = 1, resetCast: Bool = false) {
        let now = ProcessInfo.processInfo.systemUptime
        for tr in transitions { tr.resume(at: now) }
        if resetCast {
            hunt = nil
            serial = 0
            displayed.removeAll()
            entrance.removeAll()
            transitions.forEach { $0.reset() }
        }
        let age = now - start
        let velocities = hunt?.velocities(at: age, for: pets)
        if let hunt {
            for mark in hunt.sample(age) { displayed[mark.pet] = chasing(mark, age: age) }
        }
        entrance = displayed
        if let velocities {
            for (pet, v) in zip(pets, velocities) { entrance[pet]?.velocity = v }
        }
        initialDusk = dusk
        start = now
        tempo = PhotoTempo.current.factor
        if action != .tap {
            entranceTime = reduced ? 0 : (hunt == nil ? 0.21 : 0.32) * min(1.35, tempo)
            hunt = nil
            needsDisplay = true
            startClock()
            return
        }
        let world = logicalSize
        let area = huntArea
        let safeBottom = area.minY
        let zoom = huntZoom
        let positions: [CGPoint] = pets.map { pet in
            let origin = entrance[pet] ?? home(pet)
            return CGPoint(x: origin.x, y: origin.foot + 40 * zoom * pet.ratio)
        }
        let usableH = area.height
        let stops = [
            CGPoint(x: world.width * 0.78, y: safeBottom + usableH * 0.30),
            CGPoint(x: world.width * 0.22, y: safeBottom + usableH * 0.36),
            CGPoint(x: world.width * 0.50, y: safeBottom + usableH * 0.64)
        ]
        let clampedPoint = point.map {
            CGPoint(x: min(area.maxX - 12, max(area.minX + 12, $0.x)),
                    y: min(area.maxY - 18, max(area.minY + 18, $0.y)))
        }
        let target = clampedPoint ?? stops[serial % stops.count]
        serial += 1
        let chase = PawHunt(
            pets: pets, positions: positions, target: target, area: area,
            zoom: zoom, serial: serial - 1, count: count,
            velocities: reduced ? nil : velocities, button: nil,
            repeating: nil, meadowTap: point != nil && !reduced
        )
        entranceTime = reduced ? 0 : min(0.22 * min(1.35, tempo), chase.impact * 0.72)
        hunt = chase
        needsDisplay = true
        startClock()
    }

    private func startClock() {
        guard window != nil else { clock.stop(); return }
        if !clock.isRunning {
            clock.run(rate: 60, view: self) { [weak self] in
                self?.tick()
            }
        }
    }

    private func tick() {
        guard window?.isVisible == true else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let age = now - start
        let goal = targetDusk
        let blend = reduced ? 1.0 : ease(age / (0.45 * tempo))
        dusk = initialDusk + (goal - initialDusk) * blend

        if autoplay && age >= cycleDuration {
            advanceReel()
            restart()
            return
        }
        if let hunt, age >= hunt.duration + 0.65, !autoplay {
            action = .idle
            restart()
            return
        }
        if let photoActivity, age >= (photoActivity.duration + 0.45) * tempo, !autoplay {
            self.photoActivity = nil
            action = .idle
            restart()
            return
        }
        needsDisplay = true
    }

    private func ease(_ progress: Double) -> Double {
        let u = min(1, max(0, progress))
        return u * u * (3 - 2 * u)
    }

    private func home(_ pet: Pet) -> Placement {
        let world = logicalSize
        let wide = action == .walk || action == .flip || action == .nap ||
            photoActivity == .belly || photoActivity == .snack || photoActivity == .stretch || photoActivity == .jump
        let count = pets.count
        let idx = pets.firstIndex(of: pet) ?? 0
        let center = Double(world.width) / 2
        let spacing = max(spread, min(1.65, Double(world.width) / 560))
        // Rule 4 ("Show the whole route"): Keep pet feet & tallest hats comfortably between top & bottom floating Liquid Glass bars
        let safeBottom = Double(bottomSafeInset / max(0.01, worldScale))
        let safeTop = Double(topSafeInset / max(0.01, worldScale))
        let usableH = max(120.0, Double(world.height) - safeBottom - safeTop)
        let foot = max(safeBottom + 16, safeBottom + usableH * 0.16)
        let maxSoloHeightScale = max(1.0, (usableH - 22.0) / 138.0)

        let x: Double
        let scaleValue: Double
        if count == 1 {
            x = center
            let solo = photoActivity == .jump || photoActivity == .petting ? 1.52 : 1.72
            scaleValue = previewWardrobe != nil && !wide ? min(2.3, usableH * 0.84 / 121) :
                min(solo * min(1.08, spread), maxSoloHeightScale)
        } else if count == 2 {
            let offset = (idx == 0 ? -92.0 : 92.0) * spacing
            x = center + offset
            scaleValue = min((wide ? 1.06 : 1.24) * pet.ratio * spread, maxSoloHeightScale)
        } else if count > Pet.allCases.count {
            // Center each row independently so the last row can have fewer pets.
            let capacity = max(5, Int(ceil(sqrt(Double(count) * world.width / usableH * 1.5))))
            let rows = (count + capacity - 1) / capacity
            let columns = (count + rows - 1) / rows
            let fullRows = count - (columns - 1) * rows
            let row = idx < fullRows * columns ? idx / columns :
                fullRows + (idx - fullRows * columns) / (columns - 1)
            let rowCount = row < fullRows ? columns : columns - 1
            let column = idx - row * columns + max(0, row - fullRows)
            let cellW = (world.width - 30) / Double(columns)
            let cellH = (usableH - 18) / Double(rows)
            let scale = min(cellW / (wide ? 163 : 112), cellH / (wide ? 179 : 141))
            let rowFoot = safeBottom + 9 + cellH * (Double(rows - 1 - row) + (rows == 1 ? 0.22 : 0.075))
            return Placement(x: center + (Double(column) - Double(rowCount - 1) / 2) * cellW,
                             foot: rowFoot, size: scale * min(1.09, pet.ratio))
        } else {
            let anchors: [Double] = wide ? [-124, 16, 138] : [-118, 12, 124]
            x = center + anchors[idx] * spacing
            scaleValue = min((wide ? 0.94 : 1.12) * pet.ratio * spread, maxSoloHeightScale)
        }
        return Placement(x: x, foot: foot, size: scaleValue)
    }

    private func arriving(_ pet: Pet, at goal: Placement, age: Double) -> Placement {
        guard let from = entrance[pet], age < entranceTime, entranceTime > 0 else { return goal }
        let u = max(0, age / entranceTime), t = ease(u)
        var result = goal
        result.size = from.size + (goal.size - from.size) * t
        if hunt == nil {
            let v = from.velocity
            let carry = PawHunt.carry(
                speed: hypot(v.x, v.y),
                distance: hypot(goal.x - from.x, goal.foot - from.foot),
                scale: from.size, travel: entranceTime, time: age, progress: t
            )
            result.x = from.x + (goal.x - from.x) * t + carry * v.x
            result.foot = from.foot + (goal.foot - from.foot) * t + carry * v.y
        }
        return result
    }

    private func chasing(_ mark: StagePet, age: Double) -> Placement {
        let size = huntZoom * mark.pet.ratio
        let target = Placement(x: mark.x, foot: mark.up - 40 * size, size: size)
        var place = arriving(mark.pet, at: target, age: age)
        if let hunt, let toe = hunt.anchor(for: mark.pet) {
            place.size = min(place.size, hunt.pressScaleLimit)
            place.x -= toe.x * (place.size - size)
            place.foot += (toe.y - 40) * (place.size - size)
        }
        return place
    }

    override func draw(_ dirtyRect: NSRect) {
        let shape = clipRadius > 0 ? NSBezierPath(roundedRect: bounds, xRadius: clipRadius, yRadius: clipRadius) : NSBezierPath(rect: bounds)
        shape.addClip()

        // 1. Storybook Meadow Sky & Grass
        func paint(_ image: NSImage?, alpha: CGFloat) {
            guard alpha > 0, let image else { return }
            let f = max(bounds.width / image.size.width, bounds.height / image.size.height)
            let w = image.size.width * f, h = image.size.height * f
            let rect = NSRect(x: bounds.midX - w / 2, y: max(bounds.midY - h / 2, -h * 0.15), width: w, height: h)
            image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: alpha, respectFlipped: true, hints: nil)
        }
        if Self.dayImage == nil { fill(shape, rgb(0xf7e1b4)) }
        if dusk < 1 || Self.nightImage == nil { paint(Self.dayImage, alpha: 1) }
        paint(Self.nightImage, alpha: dusk)

        // 2. Pets & Effects in logical world space
        let s = worldScale
        let world = logicalSize
        let now = ProcessInfo.processInfo.systemUptime
        let age = now - start
        saved {
            scale(Double(s), Double(s))
            let actors: [(Pet, Pose, Placement)]
            if let hunt {
                let marks = hunt.sample(age)
                actors = marks.map { ($0.pet, $0.pose, chasing($0, age: age)) }
            } else {
                actors = pets.map { pet in
                    let effective: MeadowBaseAction = (action == .voice && callingPet != nil && callingPet != pet) ? .idle : (focusCalm ? .nap : action)
                    var p = effective.pose(pet, age: effective == .voice ? age : age / tempo, multi: pets.count > 1, voiceLength: voiceLength)
                    if !reduced && photoActivity == nil {
                        let offset = pets.count > 1 ? Double(pet.rawValue) * 0.36 : 0
                        if effective == .idle && !autoplay && previewWardrobe == nil {
                            let hasCustom = !forceBuiltin && (overrideCustomPet != nil || PhotoPet.custom(for: pet) != nil)
                            // Keep the messenger alert. Focus mode and explicit actions still take priority.
                            let rest = PhotoRest(age / tempo - offset, doze: !showsThought(for: pet), roll: pet.dog && !hasCustom)
                            p.look = rest.look
                            p.stretch = rest.stretch
                            p.nap = rest.nap
                            p.belly = rest.belly
                            p.t = start + age + Double(pet.rawValue) * 0.93
                        } else if effective == .nap {
                            p.nap = max(0.002, ease((age / tempo - offset / 4) / 1.35))
                        }
                    }
                    if let photoActivity {
                        let delay = pets.count > 1 ? Double(pet.rawValue) * 0.125 : 0
                        let t = max(0, age.truncatingRemainder(dividingBy: cycleDuration) / tempo - delay)
                        p.photoAction = photoActivity.rawValue
                        p.photoPhase = min(1, t / photoActivity.duration)
                    }
                    if let keys = previewKeys, !focusCalm, !reduced {
                        let key = keys.sample(now)
                        if key.level > 0 {
                            p = Pose(t: now, typing: key.level, pawL: key.left, pawR: key.right)
                            p.keySide = key.side
                        } else if keys.sample(now + 0.18).level == 0 { previewKeys = nil }
                    }
                    if let cue = reaction, cue.pet == pet, !focusCalm, !reduced, cue.phase(at: now) < 1 {
                        p = cue.gesture.pose(phase: cue.phase(at: now), clock: now)
                    }
                    return (pet, p, arriving(pet, at: home(pet), age: age))
                }
            }

            for (pet, pose, place) in actors {
                displayed[pet] = place
                let transition = transitions[pet.rawValue]
                let tracks = showsThought(for: pet)
                if tracks != transition.tracksThought { transition.tracksThought = tracks }
                saved {
                    translate(place.x, Double(world.height) - place.foot - 40 * place.size)
                    scale(place.size, place.size)
                    Effects.behind(pet, pose)
                    drawPet(pet, pose, transition: reduced ? nil : transition, clock: now, builtin: forceBuiltin, night: dusk > 0.5, overrideCustom: overrideCustomPet, previewWardrobe: previewWardrobe)
                    Effects.above(pet, pose)
                }
                if tracks, let thoughtAnchor {
                    let crown = (!reduced ? transition.thoughtCrown : nil) ?? CGPoint(x: 0, y: 55)
                    let centerY = world.height - place.foot - 40 * place.size
                    thoughtAnchor.track(CGPoint(x: (place.x + crown.x * place.size) * s,
                                                y: (centerY - crown.y * place.size) * s))
                }
            }

            if let hunt, age < hunt.impact + 0.32 {
                drawFirefly(at: hunt.target, worldHeight: Double(world.height), time: age, untilContact: hunt.impact - age)
            }
        }

        // 3. Photo Drag-Drop Highlight
    }

    private func drawFirefly(at point: CGPoint, worldHeight: Double, time: Double, untilContact: Double) {
        let blue = rgb(0x387aa1)
        let drift = reduced ? 0 : min(1, max(0, untilContact / 0.14))
        saved {
            translate(Double(point.x), worldHeight - Double(point.y))
            if untilContact <= 0 {
                let u = -untilContact / 0.32
                guard u < 1, !reduced else { return }
                for i in 0..<5 {
                    let a = Double(i) * 1.257 + 0.6
                    let radius = (i % 2 == 0 ? 30.0 : 23.0) * (1 - (1 - u) * (1 - u))
                    let x = radius * cos(a), y = radius * sin(a) - 14 * u + 8 * u * u
                    let d = 4.5 * (1 - u)
                    fill(oval(x, y, d, d), (i % 2 == 0 ? blue : .white).withAlphaComponent(1 - u))
                }
                return
            }
            translate(4 * drift * sin(time * 15), -5 * drift * sin(time * 10))
            let r = 17 + 2 * drift * cos(17 * time)
            Self.fireflyHalo.draw(fromCenter: .zero, radius: 0, toCenter: .zero, radius: r, options: [])
            let ctx = NSGraphicsContext.current!.cgContext
            ctx.rotate(by: 0.35 * drift * cos(time * 15))
            for side in [-1.0, 1.0] {
                saved {
                    translate(0, -4)
                    ctx.rotate(by: side * (0.9 + 0.38 * drift * sin(48 * time)))
                    fill(oval(0, -4, 5.5, 10), rgb(0xe3fbff), blue, 1.2)
                }
            }
            fill(oval(0, -5, 7, 7), rgb(0x344563))
            fill(oval(0, 1, 9, 10), rgb(0xffce32), rgb(0xb96c15), 1.2)
            fill(oval(-1, 2, 4, 4), .white)
        }
    }
}

struct MeadowStageView: NSViewRepresentable {
    let pets: [Pet]
    let skyMode: StageSkyMode
    let focusCalm: Bool
    let revision: Int
    let activity: PhotoActivity?
    let activityNonce: Int
    var baseAction: MeadowBaseAction? = nil
    var baseActionNonce: Int = 0
    var autoplay: Bool = false
    var forceBuiltin: Bool = false
    var previewWardrobe: PetWardrobe? = nil
    var overrideCustomPet: PhotoPet? = nil
    var topSafeInset: CGFloat = 0
    var bottomSafeInset: CGFloat = 0
    var clipRadius: CGFloat = 20
    var onDropPhotos: (([URL]) -> Void)? = nil
    var onTapFirefly: (() -> Void)? = nil
    var reaction: PawMood? = nil
    var reactionNonce = 0
    var reactionPet: Pet? = nil
    var previewGesture: PawReaction.Gesture? = nil
    var previewBeat = 0
    var thoughtAnchor: MeadowThoughtAnchor? = nil

    final class Coordinator {
        var lastActivityNonce = -1
        var lastBaseNonce = -1
        var lastAutoplay = false
        var lastMood: PawMood?
        var lastReactionPet: Pet?
        var lastReactionNonce = 0
        var lastPreviewBeat = 0
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> MeadowStageHost {
        let view = MeadowStageHost(frame: .zero)
        view.previewWardrobe = previewWardrobe
        view.onDropPhotos = onDropPhotos
        view.onTapFirefly = onTapFirefly
        view.configure(pets: pets, sky: skyMode, focusCalm: focusCalm, revision: revision, forceBuiltin: forceBuiltin, overrideCustomPet: overrideCustomPet, topSafeInset: topSafeInset, bottomSafeInset: bottomSafeInset, clipRadius: clipRadius)
        return view
    }

    func updateNSView(_ nsView: MeadowStageHost, context: Context) {
        nsView.previewWardrobe = previewWardrobe
        nsView.onDropPhotos = onDropPhotos
        nsView.onTapFirefly = onTapFirefly
        nsView.configure(pets: pets, sky: skyMode, focusCalm: focusCalm, revision: revision, forceBuiltin: forceBuiltin, overrideCustomPet: overrideCustomPet, topSafeInset: topSafeInset, bottomSafeInset: bottomSafeInset, clipRadius: clipRadius)

        if context.coordinator.lastAutoplay != autoplay {
            context.coordinator.lastAutoplay = autoplay
            nsView.setAutoplay(autoplay)
        }
        if context.coordinator.lastActivityNonce != activityNonce {
            context.coordinator.lastActivityNonce = activityNonce
            if let activity { nsView.play(photo: activity) }
        }
        if context.coordinator.lastBaseNonce != baseActionNonce {
            context.coordinator.lastBaseNonce = baseActionNonce
            if let baseAction { nsView.play(base: baseAction) }
        }
        nsView.thoughtAnchor = thoughtAnchor
        nsView.thoughtPet = reactionPet
        if context.coordinator.lastMood != reaction || context.coordinator.lastReactionNonce != reactionNonce ||
            context.coordinator.lastReactionPet != reactionPet {
            context.coordinator.lastMood = reaction
            context.coordinator.lastReactionNonce = reactionNonce
            context.coordinator.lastReactionPet = reactionPet
            nsView.react(reaction ?? .neutral, target: reactionPet, preview: previewGesture)
        }
        if previewBeat != context.coordinator.lastPreviewBeat {
            context.coordinator.lastPreviewBeat = previewBeat
            if previewBeat != 0 { nsView.previewKeyBeat() }
        }
    }
}
