import AppKit
import SwiftUI

/// A pointer has three distinct positions. The helper's window moves as it
/// approaches a target, the button events carry the actual interaction, and
/// a drag may finish before the display has time to draw even one frame.
struct PawCodexGesture {
    enum Input { case move, down, drag, up }
    enum Phase { case idle, running, pressing, pulling, releasing, dropping }
    struct Frame: Equatable {
        let point: CGPoint
        let phase: Phase
        let age: TimeInterval
        let left: Bool
    }

    private(set) var point: CGPoint
    private(set) var held = false
    private var phase = Phase.idle
    private var since: TimeInterval = 0
    private var last: TimeInterval = 0
    private var down: TimeInterval = 0
    private var left = false
    private var path: [CGPoint] = []
    private var playTime: TimeInterval = 0
    private enum DragPath { case pending, helper, recorded }
    private var dragPath = DragPath.pending

    init(at point: CGPoint) { self.point = point }

    /// For burst drags, Computer Use can animate its window *after* the
    /// mouse-up. Use that path when available, otherwise replay the input.
    mutating func followSurface(_ next: CGPoint, at now: TimeInterval) {
        guard !held, next.x.isFinite, next.y.isFinite, now >= last else { return }
        // A burst can finish onscreen while the helper is still catching up.
        // Commit the visible drop before interpreting movement toward the next click.
        if phase == .pulling {
            let visible = frame(at: now)
            if visible.phase == .dropping || visible.phase == .idle {
                phase = visible.phase
                point = visible.point
                since = now - visible.age
                path.removeAll(keepingCapacity: true)
            }
        }
        if (phase == .releasing || phase == .dropping) && now - since < 0.30,
           hypot(next.x - point.x, next.y - point.y) <= 2 { return }
        if phase == .pulling, path.count > 1, let start = path.first, let end = path.last,
           now - since < max(0.4, playTime) + 0.1 {
            let remaining = hypot(end.x - next.x, end.y - next.y)
            let length = hypot(end.x - start.x, end.y - start.y)
            let dx = next.x - start.x, dy = next.y - start.y
            if dragPath == .pending {
                // A new command can move the cursor in an unrelated direction
                // before the drag has finished playing. Keep its real drop.
                if hypot(dx, dy) < min(5, length / 2) { return }
                // A background target can jump straight to mouse-up.
                // Keep the recorded pull and cover the destination while
                // the pet catches up, even on the very first refresh.
                if remaining < 1.5 { dragPath = .recorded; return }
                let forward = dx * (end.x - start.x) + dy * (end.y - start.y)
                let cross = abs(dx * (end.y - start.y) - dy * (end.x - start.x))
                // A curved drag can open on a diagonal. Give a short
                // sideways step time to turn towards its destination.
                if forward > 0 && forward >= cross { dragPath = .helper }
                else if hypot(dx, dy) >= min(12, length / 2) { dragPath = .recorded }
                else { return }
            }
            if dragPath == .recorded && now - since < playTime { return }
            if dragPath == .helper {
                point = next
                last = now
                left = end.x < start.x
                if remaining < 1.5 {
                    phase = .dropping
                    since = now
                    path.removeAll(keepingCapacity: true)
                }
                return
            }
        }
        send(.move, to: next, at: now)
    }

    mutating func send(_ input: Input, to next: CGPoint, at now: TimeInterval) {
        guard next.x.isFinite && next.y.isFinite && now >= last else { return }
        func distance(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(b.x - a.x, b.y - a.y) }
        switch input {
        case .move:
            guard !held, distance(point, next) > 0.4 else { return }
            if phase != .running || now - last > 0.12 { since = now }
            phase = .running
            path.removeAll(keepingCapacity: true)
        case .down:
            dragPath = .pending
            held = true
            phase = .pressing
            down = now
            since = now
            path = [next]
        case .drag, .up:
            guard held else { return }
            if phase != .pulling && distance(next, path.first ?? point) > 2 {
                phase = .pulling
                since = now
            }
            if phase == .pulling && now - down < 0.12, let tail = path.last,
               distance(tail, next) > 0.25 {
                if path.count < 32 { path.append(next) }
                else { path[path.count - 1] = next }
            }
            if input == .up {
                held = false
                if phase == .pulling {
                    // Interpolate only bursts. A held, real-time drag stays
                    // on the object at all times, including direction changes.
                    if now - down < 0.12 && path.count > 1 {
                        let length = zip(path, path.dropFirst()).reduce(0.0) { $0 + distance($1.0, $1.1) }
                        playTime = min(0.48, max(0.18, length / 690))
                        since = max(now, down + 0.075)
                    } else {
                        phase = .dropping
                        since = now
                        path.removeAll()
                    }
                } else {
                    phase = .releasing
                    // Leave time for the lift, reach and contact even when
                    // down and up land in the same display frame.
                    since = max(now, down + 0.13)
                    path.removeAll()
                }
            }
        }
        if abs(next.x - point.x) > 1.5 && input != .down { left = next.x < point.x }
        point = next
        last = now
    }

    func frame(at now: TimeInterval, reduced: Bool = false) -> Frame {
        func make(_ phase: Phase, _ age: Double = 0, _ at: CGPoint? = nil) -> Frame {
            Frame(point: at ?? point, phase: phase, age: max(0, age), left: left)
        }
        let age = now - since
        if held && now - last > 15 { return make(.idle) }
        switch phase {
        case .idle: return make(.idle)
        case .running:
            return now - last < 0.115 ? make(.running, age) : make(.idle)
        case .pressing: return make(.pressing, age)
        case .pulling:
            if held {
                // Keep the paw down for the first display frame when a burst
                // straddles two callbacks. Avoid a jump to the end and back.
                if now - down < 0.022 { return make(.pressing, now - down, path.first) }
                return make(.pulling, age)
            }
            if dragPath == .helper, let end = path.last {
                // The helper can stop halfway, particularly when another
                // window wins focus. Mouse-up owns the final destination.
                if reduced { return make(age < 0.24 ? .dropping : .idle, 0, end) }
                let rest = now - last
                if rest < 0.09 { return make(.pulling, age) }
                let dx = end.x - point.x, dy = end.y - point.y
                let finish = min(0.22, max(0.08, hypot(dx, dy) / 900))
                let t = (rest - 0.09) / finish
                if t < 1 {
                    let u = t * t * (3 - 2 * t)
                    return make(.pulling, age, CGPoint(x: point.x + dx * u, y: point.y + dy * u))
                }
                let release = rest - 0.09 - finish
                return make(release < 0.30 ? .dropping : .idle, release, end)
            }
            if reduced { return age < 0.24 ? make(.dropping) : make(.idle) }
            if age < 0 { return make(.pressing, now - down, path.first) }
            if age < playTime && path.count > 1 {
                let t = age / playTime
                let progress = t * t * (3 - 2 * t) * Double(path.count - 1)
                let i = min(path.count - 2, Int(progress))
                let a = path[i], b = path[i + 1], u = progress - Double(i)
                return make(.pulling, age, CGPoint(x: a.x + (b.x - a.x) * u, y: a.y + (b.y - a.y) * u))
            }
            return age < playTime + 0.34 ? make(.dropping, age - playTime) : make(.idle)
        case .releasing, .dropping:
            if age < 0 { return make(.pressing, now - down) }
            return age < 0.30 ? make(phase, age) : make(.idle)
        }
    }

    mutating func expire(at now: TimeInterval) {
        if held && now - last > 15 { self = Self(at: point) }
    }
}

// Pick a registration point in real fur, rather than drawing a second
// cursor or a colored dot. The helper's arrow rotates inside the central
// ~20 pt. Fit a solid region per pose, including user-created silhouettes.
struct CodexPointerPose {
    private(set) var image: CGImage
    // Normalized padding outside the original sprite. A hat must never move
    // the paw's contact point or the patch that covers the helper's arrow.
    private(set) var padding: CGFloat = 0
    let anchor: CGPoint
    let minimumSide: CGFloat
    let core: CGImage

    init?(_ image: CGImage, near preferred: CGPoint, target: Int = 23) {
        let n = 80
        guard let bitmap = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8,
                                     bytesPerRow: n * 4, space: CGColorSpaceCreateDeviceRGB(),
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = bitmap.data else { return nil }
        bitmap.interpolationQuality = .high
        bitmap.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        // Largest fully opaque square ending at each pixel, capped at a
        // comfortable size so a broader tail can't displace the shoulders.
        var row = [Int](repeating: 0, count: n + 1)
        var best = Double.infinity
        var point = preferred, width = 0
        for y in 1...n {
            var corner = 0
            for x in 1...n {
                let up = row[x]
                defer { corner = up }
                guard pixels[((y - 1) * n + x) * 4 - 1] >= 207 else { row[x] = 0; continue }
                let side = min(target + 2, 1 + min(corner, up, row[x - 1]))
                row[x] = side
                guard side >= 8 else { continue }
                let cx = Double(x) - Double(side) / 2, cy = Double(y) - Double(side) / 2
                let cost = hypot(cx - preferred.x * Double(n), cy - preferred.y * Double(n))
                         + Double(max(0, target - side)) * 3
                if cost < best {
                    best = cost
                    point = CGPoint(x: cx / Double(n), y: cy / Double(n))
                    width = side
                }
            }
        }
        guard width > 0 else { return nil }
        // The thin silhouettes of running cats can be narrower than the
        // arrow. Back just its footprint with a crop of the same coat.
        let inset = CGFloat(width) * 0.34 / CGFloat(n)
        let crop = CGRect(x: (point.x - inset) * CGFloat(image.width),
                          y: (point.y - inset) * CGFloat(image.height),
                          width: inset * 2 * CGFloat(image.width), height: inset * 2 * CGFloat(image.height))
        guard let core = image.cropping(to: crop) else { return nil }
        self.core = core
        self.image = image
        self.anchor = point
        self.minimumSide = min(76, ceil(18 * Double(n) / Double(width)))
    }

    func wearing(_ look: PetWardrobe, member: RosterMember, cell: Int, dog: Bool) -> Self {
        guard !look.isEmpty, padding == 0 else { return self }
        let side = 192, margin = 48, extent = side + 2 * margin
        guard let g = CGContext(data: nil, width: extent, height: extent, bitsPerComponent: 8,
                                bytesPerRow: extent * 4, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return self }
        g.interpolationQuality = .high
        let rect = CGRect(x: margin, y: margin, width: side, height: side)
        g.draw(image, in: rect)
        PawWardrobeRenderer.drawAnimated(in: g, spriteRect: rect, maskImage: image, member: member,
                                 cellID: cell, isDog: dog, wardrobe: look)
        guard let composite = g.makeImage() else { return self }
        var result = self
        result.image = composite
        result.padding = CGFloat(margin) / CGFloat(side)
        return result
    }
}

struct CodexPointerGlyph: Equatable {
    let pose: CodexPointerPose
    let width, height: CGFloat
    let reflected: Bool
    let angle: CGFloat
    let contact: CGPoint?
    let pressing: Bool

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.pose.image === rhs.pose.image && lhs.width == rhs.width && lhs.height == rhs.height
            && lhs.reflected == rhs.reflected && lhs.angle == rhs.angle && lhs.contact == rhs.contact
            && lhs.pressing == rhs.pressing
    }

    init(_ pose: CodexPointerPose, size: CGFloat, squash: CGFloat = 1,
         reflected: Bool = false, angle: CGFloat = 0, contact: CGPoint? = nil, pressing: Bool = false) {
        self.pose = pose
        self.width = max(size, pose.minimumSide)
        self.height = max(size * squash, pose.minimumSide)
        self.reflected = reflected
        self.angle = angle
        self.contact = contact
        self.pressing = pressing
    }

    var imageSize: CGSize {
        let ratio = 1 + 2 * pose.padding
        return CGSize(width: width * ratio, height: height * ratio)
    }

    var imagePivot: CGPoint {
        let pivot = contact ?? pose.anchor
        let p = pose.padding
        return CGPoint(x: (pivot.x + p) / (1 + 2 * p), y: (pivot.y + p) / (1 + 2 * p))
    }

    // Both the desktop panel and the interactive field use the same flipped
    // coordinate system. Reflection and compression pivot on the hotspot.
    func draw(in context: CGContext, at point: CGPoint) {
        context.saveGState()
        context.translateBy(x: point.x, y: point.y)
        context.scaleBy(x: reflected ? -1 : 1, y: 1)
        context.rotate(by: angle)
        if contact == nil || pressing {
            let footprint = CGRect(x: -11, y: -11, width: 22, height: 22)
            context.saveGState()
            context.addEllipse(in: footprint)
            context.clip()
            context.scaleBy(x: 1, y: -1)
            context.draw(backing, in: footprint)
            context.draw(backing, in: footprint)
            context.restoreGState()
            if pressing {
                context.setStrokeColor(Self.rim)
                context.setLineWidth(2)
                context.strokeEllipse(in: footprint.insetBy(dx: 1, dy: 1))
            }
        }
        let pivot = imagePivot
        context.translateBy(x: -imageSize.width * pivot.x, y: imageSize.height * (1 - pivot.y))
        context.scaleBy(x: 1, y: -1)
        context.interpolationQuality = .high
        context.setShadow(offset: CGSize(width: 0, height: -1.6), blur: 3.2,
                          color: CGColor(gray: 0, alpha: 0.45))
        context.draw(pose.image, in: CGRect(origin: .zero, size: imageSize))
        context.restoreGState()
    }

    // A press temporarily exposes the cursor under the raised toe. Cover it
    // with the same small paw stamp in the preview and the desktop layer.
    static let rim = CGColor(red: 1, green: 0.91, blue: 0.73, alpha: 1)
    private static let stamp: CGImage? = {
        guard let ctx = CGContext(data: nil, width: 88, height: 88, bitsPerComponent: 8, bytesPerRow: 352,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(red: 0.93, green: 0.53, blue: 0.27, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 88, height: 88))
        ctx.setFillColor(CGColor(red: 1, green: 0.97, blue: 0.88, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: 26, y: 17, width: 36, height: 28))
        for (x, y) in [(14, 39), (29, 53), (46, 53), (61, 39)] {
            ctx.fillEllipse(in: CGRect(x: x, y: y, width: 13, height: 17))
        }
        return ctx.makeImage()
    }()
    var backing: CGImage { pressing ? Self.stamp ?? pose.core : pose.core }
}

@MainActor final class CodexPointerArt {
    let slot: RosterSlot?
    private let paw: CodexPointerPose?
    let footprint: CodexPointerGlyph?
    private var poses = [Int: CodexPointerPose]()
    private(set) var revision: Int?
    private var wardrobe = PawAgentLooks()
    private var daily = PetWardrobe.empty
    private var dressed = [Int: [Int: CodexPointerPose]]()
    private var requested = Set<Int>()
    var onReady: (() -> Void)?

    func refreshLooks(_ revision: Int) {
        guard self.revision != revision, let slot else { return }
        self.revision = revision
        wardrobe = .load(slot.member)
        daily = PawWardrobeStore.shared.wardrobe(for: slot.member)
        requested.removeAll()
        dressed.removeAll()
        prepare(pointer: 1)
    }

    // Render each outfit once per pet, off the pointer's tracking loop. Keep
    // the original opaque pose available even on the first cold frame.
    func prepare(pointer number: Int) {
        guard let slot, let revision, requested.insert(number).inserted else { return }
        let look = wardrobe.wardrobe(for: .codexSlot(number), daily: daily)
        guard !look.isEmpty else { return }
        let originals = poses
        let member = slot.member, dog = slot.isDog
        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                var frames = [Int: CodexPointerPose]()
                for (cell, pose) in originals where cell != 10 {
                    frames[cell] = pose.wearing(look, member: member, cell: cell, dog: dog)
                }
                return frames
            }.value
            guard let self, self.revision == revision else { return }
            self.dressed[number] = result
            self.onReady?()
        }
    }

    init(slot: RosterSlot?) {
        self.slot = slot
        self.paw = PawCursorStyle(slot).artwork.flatMap { CodexPointerPose($0, near: CGPoint(x: 0.5, y: 0.5), target: 51) }
        self.footprint = Self.makePrint(dog: slot?.isDog ?? true).map { CodexPointerGlyph($0, size: 35) }
        let pet = slot?.slot ?? .bai
        let custom = slot?.record.flatMap { record in
            PhotoPet.custom(for: pet).flatMap { $0.record.id == record.id ? $0 : nil }
        }
        for cell in [0, 2, 3, 4, 5, 6, 7, 10, 16, 17, 18, 19, 24, 25, 26, 27, 30, 34, 35] {
            let image: CGImage
            if let custom, custom.frames.indices.contains(cell) { image = custom.frames[cell] }
            else if slot?.record == nil, Portraits.available { image = Portraits.plainImage(pet: pet, cellID: cell) }
            else { continue }
            let preferred: CGPoint
            switch cell {
            case 2:
                // The raised pad lies in front of the chest. Its center is
                // also opaque, so a press lands directly on the target.
                let pad = [CGPoint(x: 164, y: 186), CGPoint(x: 148, y: 201), CGPoint(x: 211, y: 194)]
                let p = pad[custom?.record.actor.modelIndex ?? pet.modelIndex]
                preferred = CGPoint(x: p.x / 320, y: p.y / 320)
            case 24...34: preferred = CGPoint(x: 0.70, y: 0.63)
            case 4...7, 16...19: preferred = CGPoint(x: 0.54, y: 0.61)
            default: preferred = CGPoint(x: 0.55, y: 0.59)
            }
            poses[cell] = CodexPointerPose(image, near: preferred)
        }
    }

    private static func makePrint(dog: Bool) -> CodexPointerPose? {
        guard let c = CGContext(data: nil, width: 140, height: 140, bitsPerComponent: 8, bytesPerRow: 560,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let color = dog ? CGColor(red: 0.74, green: 0.44, blue: 0.30, alpha: 1)
                        : CGColor(red: 0.47, green: 0.33, blue: 0.26, alpha: 1)
        c.setFillColor(color)
        c.fillEllipse(in: CGRect(x: 23, y: 3, width: 94, height: 88))
        for (x, y) in [(2, 77), (35, 103), (76, 103), (109, 77)] {
            c.fillEllipse(in: CGRect(x: x, y: y, width: 29, height: 34))
        }
        return c.makeImage().flatMap { CodexPointerPose($0, near: CGPoint(x: 0.5, y: 0.66), target: 39) }
    }

    func pawGlyph() -> CodexPointerGlyph? {
        paw.map { CodexPointerGlyph($0, size: 37) }
    }

    func glyph(frame: PawCodexGesture.Frame, style: PawCodexPointerStyle, reduced: Bool,
               flipped: Bool?, below: Bool, compact: Bool = false, freePaws: Bool = false,
               nearToy: Bool = false, pointer: Int = 1) -> CodexPointerGlyph? {
        let number = (max(1, pointer) - 1) % max(1, PawAgentLooks.palette.count) + 1
        if style == .pet { prepare(pointer: number) }
        let poses = dressed[number] ?? self.poses
        let t = frame.age
        let left = flipped ?? frame.left
        if style == .paw || poses.isEmpty {
            guard let paw else { return nil }
            let tilt: Double, size: Double
            switch frame.phase {
            case .idle: tilt = 0; size = 39
            case .running: tilt = reduced ? 0 : sin(t * 24) * 0.16; size = 39
            case .pressing: tilt = 0; size = 33
            case .pulling: tilt = reduced ? 0 : -0.32; size = 36
            case .releasing, .dropping: tilt = 0; size = reduced ? 38 : 38 + max(0, 1 - t / 0.18) * 5
            }
            return CodexPointerGlyph(paw, size: size, reflected: left, angle: tilt,
                                     contact: nearToy ? CGPoint(x: 0.68, y: 0.14) : nil)
        }
        let pressing = frame.phase == .pressing
        let releasing = frame.phase == .releasing && t < (reduced ? 0.10 : 0.24)
        if pressing || releasing {
            // Keep the shoulder in place as the toe travels down to the
            // hotspot. The extended foreleg remains visible outside a coat.
            let reach = reduced ? 1.0 : pressing ? min(1, t / 0.105) : min(1, max(0, (0.24 - t) / 0.15))
            let cell = below ? (reach < 0.6 ? 35 : 34) : (reach < 0.43 ? 26 : reach < 0.90 ? 25 : 27)
            if let pose = poses[cell] {
                let pet = slot?.record?.actor ?? slot?.slot ?? .bai
                let index = cell - 24
                let side = PawHunt.sizes[pet.modelIndex][index]
                let toe = PawHunt.contact(pet, cell: index, side: 1)
                let pivot = below ? CGPoint(x: 0.5 + toe.x / side, y: 302.0 / 320 + (toe.y - 40) / side)
                                  : CGPoint(x: 291.0 / 320, y: 295.0 / 320)
                let lift = 1 - reach
                let contact = CGPoint(x: pivot.x + 0.03 * lift, y: pivot.y + (below ? -1 : 1) * 0.10 * lift)
                return CodexPointerGlyph(pose, size: side * 0.72, reflected: left,
                                         contact: contact, pressing: !freePaws)
            }
        }
        if freePaws && (nearToy || frame.phase == .pulling || frame.phase == .dropping) {
            // The helper is stationary at takeoff, or this is the local field.
            // Aim the actual extended toe at the moving object.
            let pulling = frame.phase == .pulling
            let cell = below ? 34 : pulling && !reduced && Int(t * 10) % 2 == 0 ? 27 : 30
            if let pose = poses[cell] {
                let pet = slot?.record?.actor ?? slot?.slot ?? .bai
                let index = cell - 24
                let toe = PawHunt.contact(pet, cell: index, side: 1)
                let length = PawHunt.sizes[pet.modelIndex][index]
                let contact = CGPoint(x: 0.5 + toe.x / length, y: 302.0 / 320 + (toe.y - 40) / length)
                let lift: Double
                switch frame.phase {
                case .running, .idle: lift = 1
                case .pressing: lift = reduced ? 0 : max(0, 1 - t / 0.075)
                case .pulling: lift = 0
                case .releasing, .dropping: lift = reduced ? 1 : min(1, max(0, (t - 0.06) / 0.21))
                }
                return CodexPointerGlyph(pose, size: 77, reflected: left,
                    contact: CGPoint(x: contact.x + lift * 0.12, y: contact.y + (below ? -1 : 1) * lift * 0.13))
            }
        }
        let cell: Int, size: CGFloat
        var squash = 1.0
        switch frame.phase {
        case .idle:
            // The sleeping frame hides headwear. Keep dressed pets seated.
            cell = compact && dressed[number] == nil ? 10 : 0
            size = compact ? 54 : 71
        case .running:
            let stride = slot?.isDog == false ? [4, 5, 6, 7] : [17, 18, 19, 16]
            cell = reduced ? 4 : stride[Int(t * 15) % stride.count]
            size = slot?.isDog == false ? 86 : 78
        case .pressing:
            cell = !reduced && t < 0.09 ? 3 : 2
            size = 74
            if !reduced { squash = 1 - 0.11 * min(1, t / 0.075) }
        case .pulling:
            cell = below ? 34 : !reduced && Int(t * 10) % 2 == 0 ? 27 : 30
            size = 77
        case .releasing:
            cell = t < 0.105 ? 2 : 0
            size = 72
            if !reduced { squash = 1 - 0.10 * max(0, 1 - t / 0.07) + 0.04 * sin(.pi * min(1, t / 0.2)) }
        case .dropping: cell = 0; size = 70
        }
        guard let pose = poses[cell] ?? poses[0] else { return pawGlyph() }
        return CodexPointerGlyph(pose, size: size, squash: squash, reflected: left)
    }
}

/// Keep the panel still while the pet crosses a display. Moving an NSWindow
/// for every sample blocks on the window server and can miss the next v-sync.
/// The compositor moves the original artwork directly. The transparent
/// host ignores mouse events and never takes focus.
@MainActor final class CodexPointerOverlay {
    private let panel: NSPanel
    private let canvas = CALayer()
    private let coat = CALayer()
    private let body = CALayer()
    private var glyph: CodexPointerGlyph?
    private let trail = CALayer()
    private let previousStep = CALayer()
    private let step = CALayer()
    private var printGlyph: CodexPointerGlyph?
    private var orderedAbove: Int?
    private var recheckOrderAt: TimeInterval?
    private var lastSource: CGPoint?
    private var lastMovement: TimeInterval = 0
    private var lastAnchor: CGPoint?
    private var lastParked: CGPoint?
    var isVisible: Bool { panel.isVisible }

    init() {
        let box = CGRect(x: 0, y: 0, width: 184, height: 184)
        panel = NSPanel(contentRect: NSScreen.screens.first?.frame ?? box,
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        canvas.bounds = box
        panel.isReleasedWhenClosed = false
        panel.hasShadow = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isExcludedFromWindowsMenu = true
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        let host = NSView(frame: CGRect(origin: .zero, size: panel.frame.size))
        host.wantsLayer = true
        panel.contentView = host
        trail.isHidden = true
        trail.masksToBounds = true
        trail.contentsRect = CGRect(x: 0.35, y: 0.35, width: 0.3, height: 0.3)
        host.layer?.addSublayer(trail)
        previousStep.isHidden = true
        host.layer?.addSublayer(previousStep)
        step.isHidden = true
        host.layer?.addSublayer(step)
        host.layer?.addSublayer(canvas)
        coat.bounds = CGRect(x: 0, y: 0, width: 22, height: 22)
        coat.cornerRadius = 11
        coat.borderColor = CodexPointerGlyph.rim
        coat.masksToBounds = true
        coat.position = CGPoint(x: box.midX, y: box.midY)
        canvas.addSublayer(coat)
        body.position = coat.position
        body.shadowColor = CGColor(gray: 0, alpha: 1)
        body.shadowOpacity = 0.45
        body.shadowOffset = CGSize(width: 0, height: -1.6)
        body.shadowRadius = 1.6
        canvas.addSublayer(body)
        panel.setAccessibilityElement(false)
    }

    private func pose(_ new: CodexPointerGlyph) {
        guard glyph != new else { return }
        if glyph?.pose.image !== new.pose.image || glyph?.pressing != new.pressing {
            body.contents = new.pose.image
            coat.contents = new.backing
        }
        glyph = new
        coat.isHidden = new.contact != nil && !new.pressing
        coat.borderWidth = new.pressing ? 2 : 0
        let pivot = new.imagePivot
        // Layer coordinates point up, while the artwork uses a top-left origin.
        body.anchorPoint = CGPoint(x: pivot.x, y: 1 - pivot.y)
        body.bounds = CGRect(origin: .zero, size: new.imageSize)
        canvas.setAffineTransform(CGAffineTransform(scaleX: new.reflected ? -1 : 1, y: 1)
            .rotated(by: -new.angle))
    }

    private func place(_ center: CGPoint, from anchor: CGPoint? = nil, parked: CGPoint? = nil) {
        if let screen = NSScreen.screens.first(where: {
            let frame = $0.frame
            return center.x >= frame.minX && center.x < frame.maxX
                && center.y > frame.minY && center.y <= frame.maxY
        }), panel.frame != screen.frame {
            panel.setFrame(screen.frame, display: false)
        }
        let x = center.x - panel.frame.minX, y = center.y - panel.frame.minY
        let dx = (anchor?.x ?? center.x) - center.x, dy = (anchor?.y ?? center.y) - center.y
        let length = hypot(dx, dy)
        let join = parked == nil && length > 3 && length < 49 && glyph?.contact == nil
        let middle = CGPoint(x: x + dx / 2, y: y + dy / 2)
        let origin = CGPoint(x: (join ? middle.x : x).rounded(), y: (join ? middle.y : y).rounded())
        let moved = canvas.position != origin
        if moved { canvas.position = origin }
        guard moved || lastAnchor != anchor || lastParked != parked else { return }
        lastAnchor = anchor
        lastParked = parked

        // The pet's body spans consecutive positions for a single refresh.
        // A jump needs only a brief print at takeoff, never a stretched tail.
        trail.isHidden = !join
        if join, let glyph {
            trail.bounds = CGRect(x: 0, y: 0, width: length + 23, height: 23)
            trail.cornerRadius = 11.5
            trail.position = middle
            trail.setAffineTransform(CGAffineTransform(rotationAngle: atan2(dy, dx)))
            trail.contents = glyph.pose.core
        }
        stamp(step, at: parked ?? (length >= 49 ? anchor : nil))
        // A second command can move the software cursor while the pet is
        // still pulling. Cover both sides of that refresh independently
        // of the pet, without diverting the drag from its real destination.
        if let parked, let anchor, hypot(parked.x - anchor.x, parked.y - anchor.y) > 3 {
            stamp(previousStep, at: anchor)
        } else { previousStep.isHidden = true }
    }

    private func stamp(_ layer: CALayer, at mark: CGPoint?) {
        guard let mark, let printGlyph else { layer.isHidden = true; return }
        layer.bounds = CGRect(x: 0, y: 0, width: printGlyph.width, height: printGlyph.height)
        let point = printGlyph.pose.anchor
        layer.anchorPoint = CGPoint(x: point.x, y: 1 - point.y)
        layer.position = CGPoint(x: mark.x - panel.frame.minX, y: mark.y - panel.frame.minY)
        layer.contents = printGlyph.pose.image
        layer.isHidden = false
    }

    /// Move already-rendered pixels before scheduling the next pose.
    func follow(_ center: CGPoint, from previous: CGPoint) {
        guard panel.isVisible else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if lastParked != nil {
            // The body is already playing an input drag. Keep its path intact
            // if the helper starts moving the underlying pointer again.
            let current = CGPoint(x: panel.frame.minX + canvas.position.x, y: panel.frame.minY + canvas.position.y)
            place(current, from: previous, parked: center)
        } else {
            place(center, from: previous)
        }
        CATransaction.commit()
        CATransaction.flush()
    }

    func show(_ glyph: CodexPointerGlyph?, at center: CGPoint, above spot: PawCodexHotspot,
              refresh: Bool, from anchor: CGPoint? = nil, printGlyph: CodexPointerGlyph? = nil,
              parked: CGPoint? = nil) {
        guard let glyph else { hide(); return }
        self.printGlyph = printGlyph
        let id = Int(spot.window)
        let level = spot.level == 0 ? 0 : spot.level + 1
        let changed = panel.level.rawValue != level
        if changed { panel.level = NSWindow.Level(rawValue: level) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pose(glyph)
        place(center, from: anchor, parked: parked)
        CATransaction.commit()
        // Preserve foreground occlusion when the helper operates in the
        // background. Reordering a moving panel can stall for a display frame.
        let order = !panel.isVisible || changed || orderedAbove != id
        let now = CACurrentMediaTime()
        let moved = lastSource != spot.point
        let restart = moved && now - lastMovement > 0.075
        if moved { lastSource = spot.point; lastMovement = now }
        if moved || order { CATransaction.flush() }
        if level == 0 {
            // The window server can restack an app after the first frame
            // of a Space transition. Reassert just once when it settles.
            if order { recheckOrderAt = now + 0.055 }
            let still = now - lastMovement > 0.055
            let recheck = recheckOrderAt.map { now >= $0 } ?? false
            if order || restart || (still && (refresh || recheck)) {
                panel.order(.above, relativeTo: id)
                if recheck { recheckOrderAt = nil }
            }
        } else if order {
            recheckOrderAt = nil
            panel.orderFront(nil)
        }
        orderedAbove = id
    }

    func hide() {
        if panel.isVisible { panel.orderOut(nil) }
    }
}

/// Exercise the same gesture state machine against real mouse input, confined
/// to this view. A local cursor rect is automatically restored on exit.
private struct CodexPointerField: NSViewRepresentable {
    let lead: RosterSlot?
    let style: PawCodexPointerStyle?
    let reduced: Bool
    let revision: Int

    func makeNSView(context: Context) -> Meadow { Meadow() }
    func updateNSView(_ view: Meadow, context: Context) {
        view.configure(lead: lead, style: style, reduced: reduced, revision: revision)
    }

    final class Meadow: NSView {
        override var isFlipped: Bool { true }
        private var style: PawCodexPointerStyle?
        private var art: CodexPointerArt?
        private var reduced = false
        private var gesture: PawCodexGesture?
        private var tick: Timer?
        private var area: NSTrackingArea?
        private var ball: CGPoint?
        private var grab: CGSize?
        private var facingLeft: Bool?
        private let blank = NSCursor(image: NSImage(size: NSSize(width: 2, height: 2)), hotSpot: .zero)

        func configure(lead: RosterSlot?, style: PawCodexPointerStyle?, reduced: Bool, revision: Int) {
            if art == nil || art?.slot != lead {
                art = CodexPointerArt(slot: lead)
                art?.onReady = { [weak self] in self?.needsDisplay = true }
            }
            if style == .pet { art?.refreshLooks(revision) }
            self.reduced = reduced
            if self.style != style {
                self.style = style
                facingLeft = nil
                grab = nil
                gesture = nil
                window?.invalidateCursorRects(for: self)
            }
            needsDisplay = true
        }

        override func resetCursorRects() {
            if style != nil { addCursorRect(visibleRect, cursor: blank) }
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let area { removeTrackingArea(area) }
            let tracking = NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInKeyWindow,
                .inVisibleRect, .mouseEnteredAndExited], owner: self)
            area = tracking
            addTrackingArea(tracking)
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if newWindow == nil {
                tick?.invalidate()
                tick = nil
                gesture = nil
                grab = nil
            }
            super.viewWillMove(toWindow: newWindow)
        }

        private var start: CGPoint { CGPoint(x: bounds.width * 0.36, y: bounds.height * 0.64) }
        private var toy: CGPoint { ball ?? CGPoint(x: bounds.width * 0.68, y: bounds.height * 0.68) }

        override func mouseEntered(with event: NSEvent) { handle(.move, event) }
        override func mouseMoved(with event: NSEvent) { handle(.move, event) }
        override func mouseDown(with event: NSEvent) { handle(.down, event) }
        override func mouseDragged(with event: NSEvent) { handle(.drag, event) }
        override func mouseUp(with event: NSEvent) { handle(.up, event) }
        override func mouseExited(with event: NSEvent) {
            if gesture?.held != true { gesture = nil; facingLeft = nil; needsDisplay = true }
        }

        private func handle(_ input: PawCodexGesture.Input, _ event: NSEvent) {
            guard style != nil else { return }
            interact(input, at: convert(event.locationInWindow, from: nil))
        }

        func interact(_ input: PawCodexGesture.Input, at p: CGPoint) {
            let point = CGPoint(x: min(max(0, p.x), bounds.width), y: min(max(0, p.y), bounds.height))
            if gesture == nil { gesture = PawCodexGesture(at: start) }
            gesture?.send(input, to: point, at: CACurrentMediaTime())
            if input == .down || input == .move {
                let near = hypot(point.x - toy.x, point.y - toy.y) < 25
                if near {
                    if facingLeft == nil { facingLeft = gesture?.frame(at: CACurrentMediaTime()).left }
                    if input == .down { grab = CGSize(width: toy.x - point.x, height: toy.y - point.y) }
                } else {
                    facingLeft = nil
                    grab = nil
                }
            }
            if let grab, input == .drag || input == .up {
                ball = CGPoint(x: min(max(17, point.x + grab.width), bounds.width - 17),
                               y: min(max(17, point.y + grab.height), bounds.height - 17))
            }
            if input == .up {
                grab = nil
                if !bounds.contains(p) { gesture = nil }
            }
            needsDisplay = true
            if tick == nil {
                let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] timer in
                    MainActor.assumeIsolated {
                        guard let self else { timer.invalidate(); return }
                        self.needsDisplay = true
                        let frame = self.gesture?.frame(at: CACurrentMediaTime(), reduced: self.reduced)
                        if frame == nil || frame?.phase == .idle ||
                            (frame?.phase == .pressing && (frame?.age ?? 0) > 0.16) {
                            timer.invalidate()
                            self.tick = nil
                        }
                    }
                }
                tick = timer
                RunLoop.main.add(timer, forMode: .common)
            }
        }

        override func draw(_ dirtyRect: NSRect) {
            guard let ctx = NSGraphicsContext.current?.cgContext else { return }
            ctx.clear(bounds)
            guard let style, let art else {
                NSCursor.arrow.image.draw(at: start, from: .zero, operation: .sourceOver, fraction: 1)
                return
            }
            let frame = (gesture ?? PawCodexGesture(at: start)).frame(at: CACurrentMediaTime(), reduced: reduced)
            drawBall(in: ctx)
            // Keep the same paw on the ball when the user reverses a drag.
            let near = hypot(frame.point.x - toy.x, frame.point.y - toy.y) < 25
            let side = frame.point.x < 72 ? true : bounds.width - frame.point.x < 72 ? false : facingLeft
            let glyph = art.glyph(frame: frame, style: style, reduced: reduced, flipped: side,
                                  below: frame.point.y < 72, freePaws: true, nearToy: near)
            glyph?.draw(in: ctx, at: frame.point)
        }

        private func drawBall(in ctx: CGContext) {
            ctx.saveGState()
            ctx.translateBy(x: toy.x, y: toy.y)
            ctx.setFillColor(CGColor(gray: 0, alpha: 0.2))
            ctx.fillEllipse(in: CGRect(x: -16, y: 11, width: 32, height: 6))
            let circle = CGRect(x: -15, y: -15, width: 30, height: 30)
            ctx.addEllipse(in: circle)
            ctx.clip()
            NSGradient(starting: NSColor(srgbRed: 1, green: 0.67, blue: 0.26, alpha: 1),
                       ending: NSColor(srgbRed: 0.74, green: 0.19, blue: 0.05, alpha: 1))?
                .draw(in: NSBezierPath(ovalIn: circle), relativeCenterPosition: NSPoint(x: -0.5, y: -0.5))
            if !reduced { ctx.rotate(by: toy.x / 15) }
            ctx.setStrokeColor(CGColor(red: 1, green: 0.94, blue: 0.78, alpha: 0.92))
            ctx.setLineWidth(3)
            for x in [-27, 5] { ctx.strokeEllipse(in: CGRect(x: x, y: -17, width: 22, height: 34)) }
            ctx.restoreGState()
        }
    }
}

struct PawCodexPointerSettings: View {
    @ObservedObject var state: AppState
    private var lead: RosterSlot? { state.primarySlot }
    @PawViewState private var agentPet: RosterMember?
    @Binding var style: PawCodexPointerStyle?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduced
    @PawViewState private var precise = CGPreflightListenEventAccess()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(PawL10n.tr("电脑操作时的指针", "Computer Use pointer")).font(.system(size: 14, weight: .semibold))
                    .help(PawL10n.tr("宠物在原桌面盖住 Codex 的箭头。已授权「辅助功能」时跟随更快。快速移动或切换窗口时，箭头仍可能短暂出现。",
                                     "Covers Codex's pointer on your desktop. Granting Accessibility lowers latency. The arrow may appear briefly during fast jumps or window switches."))
                Spacer()
                if style == .pet, let lead {
                    Button(PawL10n.tr("Agent 穿搭…", "Agent Outfits…")) { agentPet = lead.member }
                        .controlSize(.small)
                        .accessibilityIdentifier("codex.pointer.looks")
                }
                Picker(PawL10n.tr("电脑操作时的指针", "Computer Use pointer"), selection: $style) {
                    Text(PawL10n.tr("关闭", "Off")).tag(PawCodexPointerStyle?.none)
                    Text(PawL10n.tr("宠物", "Pet")).tag(PawCodexPointerStyle?.some(.pet))
                    Text(PawL10n.tr("爪爪指针", "Paw")).tag(PawCodexPointerStyle?.some(.paw))
                }
                .labelsHidden().pickerStyle(.segmented).frame(width: 273)
                .accessibilityIdentifier("codex.pointer.style")
            }
            GeometryReader { proxy in
                let size = proxy.size
                ZStack(alignment: .topLeading) {
                    if let field = NSImage(named: scheme == .dark ? "Night" : "Day") {
                        // The crop extends over the picker and permission link.
                        // Only the meadow should receive input inside its frame.
                        Image(nsImage: field).resizable().scaledToFill()
                            .frame(width: size.width, height: size.height)
                            .allowsHitTesting(false)
                    }
                    if style != nil {
                        Label(PawL10n.tr("移动、轻点，或拖动小球", "Move, click, or drag the ball"), systemImage: "hand.draw")
                            .font(.system(size: 12, weight: .medium))
                            .padding(.horizontal, 11).padding(.vertical, 6)
                            .background(.regularMaterial, in: Capsule()).padding(12)
                            .allowsHitTesting(false)
                    }
                    CodexPointerField(lead: lead, style: style, reduced: reduced, revision: state.wardrobeRevision)
                        .frame(width: size.width, height: size.height)
                }
                .frame(width: size.width, height: size.height)
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(PawL10n.tr("宠物鼠标预览", "Pet cursor preview"))
            }
            HStack(spacing: 6) {
                if style == nil {
                    Text(PawL10n.tr("保留 Codex 原来的指针。选择「宠物」或「爪爪指针」试试。",
                                    "Keeps Codex's original pointer. Choose Pet or Paw to try it out."))
                } else if !precise {
                    Text(PawL10n.tr("当前可跟随移动。识别实际点击和拖拽需要允许爪爪使用「输入监控」。",
                                    "Following pointer motion. Allow Input Monitoring for precise click and drag reactions."))
                    Spacer(minLength: 0)
                    Button(PawL10n.tr("开启精确动作…", "Enable precise actions…")) {
                        if CGRequestListenEventAccess() { precise = true }
                        else if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .buttonStyle(.link)
                } else if style == .pet {
                    let name = lead?.displayName ?? PawL10n.tr("小白", "Bai")
                    Text(PawL10n.tr("Codex 操作时，\(name)会跑到目标旁，伸爪轻拍，拖动时按住，放下后收爪。",
                                    "While Codex operates, \(name) runs beside the target, taps on click, holds while dragging, and releases on drop."))
                } else {
                    Text(PawL10n.tr("小爪子跟随 Codex 移动，按下时轻轻收紧，拖动时倾斜，松开再弹起。",
                                    "A paw follows Codex, tightens on press, tilts while dragging, and springs back on release."))
                }
            }
            .font(.system(size: 12.5)).foregroundStyle(PawTheme.muted).lineLimit(2)
        }
        .padding(13).background(PawTheme.well, in: RoundedRectangle(cornerRadius: 14))
        .sheet(item: $agentPet) { member in PawAgentLooksView(member: member, state: state, pointers: true) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            precise = CGPreflightListenEventAccess()
        }
    }
}
