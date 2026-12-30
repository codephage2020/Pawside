import AppKit

enum ShiftStyle: Int, CaseIterable, Identifiable {
    case random = 0
    case bicker = 1
    case friendly = 2
    case nudge = 3

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .random: return PawL10n.tr("随机小剧场", "Surprise me")
        case .bicker: return PawL10n.tr("对峙吵架", "Playful standoff")
        case .friendly: return PawL10n.tr("碰鼻交接", "Nose boop")
        case .nudge: return PawL10n.tr("拍醒催班", "Wake-up tap")
        }
    }

    var shortTitle: String {
        switch self {
        case .random: return PawL10n.tr("随机", "Random")
        case .bicker: return PawL10n.tr("吵架", "Standoff")
        case .friendly: return PawL10n.tr("友好", "Friendly")
        case .nudge: return PawL10n.tr("催醒", "Wake up")
        }
    }

    var subtitle: String {
        switch self {
        case .random: return PawL10n.tr("三种换班剧情随机轮演，每次都有惊喜", "Choose a different handoff at random.")
        case .bicker: return PawL10n.tr("贴脸低头怒目对峙、互怼拍爪赶下班", "Trade stern looks and a few playful swats.")
        case .friendly: return PawL10n.tr("嗅闻贴贴、挥爪击掌的温暖交接", "Touch noses and exchange a high five.")
        case .nudge: return PawL10n.tr("拍醒犯困的前辈，伸个懒腰再去补觉", "Wake a sleepy friend with a paw tap before taking a nap.")
        }
    }

    var icon: String {
        switch self {
        case .random: return "sparkles"
        case .bicker: return "flame.fill"
        case .friendly: return "heart.fill"
        case .nudge: return "alarm.fill"
        }
    }

    static var current: ShiftStyle {
        get { ShiftStyle(rawValue: prefs.integer(forKey: "pawShiftStyle")) ?? .random }
        set { prefs.set(newValue.rawValue, forKey: "pawShiftStyle") }
    }
}

enum ShiftScenario: Int, CaseIterable {
    case bicker = 0
    case friendly = 1
    case nudge = 2

    var title: String {
        switch self {
        case .bicker: return PawL10n.tr("对峙吵架", "Playful standoff")
        case .friendly: return PawL10n.tr("碰鼻交接", "Nose boop")
        case .nudge: return PawL10n.tr("拍醒催班", "Wake-up tap")
        }
    }

    static func resolve(style: ShiftStyle, previous: ShiftScenario?) -> ShiftScenario {
        switch style {
        case .bicker: return .bicker
        case .friendly: return .friendly
        case .nudge: return .nudge
        case .random:
            let candidates = allCases.filter { $0 != previous }
            return candidates.randomElement() ?? .bicker
        }
    }
}

enum ShiftComicMark: Equatable {
    case none
    case anger     // 💢 comic vein mark
    case heart     // ♥ warm pink heart
    case exclaim   // ! surprised exclamation
    case spark     // ✦ slap/paw impact spark
    case sweat     // 💧 flustered sweat drop
}

struct ShiftOverlayVisual: Equatable {
    var bubbleText: String? = nil
    var bubbleTint: Int = 0x35242b
    var bubbleAlpha: Double = 0
    var mark: ShiftComicMark = .none
    var markAlpha: Double = 0
    var markPulse: Double = 0
    var markSide: Double = 1
}

struct ShiftActorSpec {
    let member: RosterMember
    let slot: Pet
    let custom: PhotoPet?
    let name: String
    let isDog: Bool
    let voicePet: VoicePet

    var builtin: Bool { custom == nil }
    var selfPronoun: String { isDog ? "本汪" : "本喵" }
}

struct ShiftVoiceCue {
    let time: Double
    let isIncoming: Bool
}

struct ShiftActorFrame {
    let pos: CGPoint
    let pose: Pose
    let alpha: Double
    let factor: Double
    let visual: ShiftOverlayVisual
    let depth: Double
}

struct ShiftChangeFrame {
    let outgoing: ShiftActorFrame
    let incoming: ShiftActorFrame
    let finished: Bool
}

/// Choreographs a 2-pet handoff sequence (walk-in -> face-to-face interaction -> outgoing exits -> incoming takes over).
final class ShiftChangeSession {
    let outgoing: ShiftActorSpec
    let incoming: ShiftActorSpec
    let scenario: ShiftScenario
    let startTime: Double
    let duration: Double
    let deskSpot: CGPoint
    let finalSide: Double
    let zoom: Double

    private let enterFromLeft: Bool
    private let meetCenter: CGPoint
    private let outMeetX: Double
    private let inMeetX: Double
    private let enterStartX: Double
    private let exitEndX: Double
    private let outLine1: String
    private let outLine2: String
    private let inLine1: String
    private let inLine2: String
    private let inTakeoverLine: String
    private let voiceCues: [ShiftVoiceCue]
    private var triggeredCues = Set<Int>()
    private var pausedOffset = 0.0

    init(
        outgoing: ShiftActorSpec,
        incoming: ShiftActorSpec,
        scenario: ShiftScenario,
        deskSpot: CGPoint,
        screenRect: CGRect,
        finalSide: Double,
        zoom: Double,
        startTime: Double
    ) {
        self.outgoing = outgoing
        self.incoming = incoming
        self.scenario = scenario
        self.deskSpot = deskSpot
        self.finalSide = finalSide
        self.zoom = zoom
        self.startTime = startTime

        // Decide which side the incoming pet enters from based on available room.
        // Prefer entering from the left (matching the classic shift-change staging),
        // unless the desk spot is tucked against the left edge of the screen.
        let leftSpace = deskSpot.x - screenRect.minX
        let rightSpace = screenRect.maxX - deskSpot.x
        let preferLeft = leftSpace >= 175 * zoom || leftSpace >= rightSpace
        self.enterFromLeft = preferLeft

        let dir: Double = preferLeft ? 1.0 : -1.0 // direction of travel from entry -> exit
        let avgScale = zoom * (outgoing.slot.ratio + incoming.slot.ratio) * 0.5
        let faceGap = max(46.0, 74.0 * avgScale)
        let travelDist = max(135.0, 210.0 * zoom)

        // Keep the meeting point safely inside the visible desktop so both pets & bubbles show cleanly.
        let minMeetX = screenRect.minX + max(95.0, 125.0 * zoom)
        let maxMeetX = screenRect.maxX - max(95.0, 125.0 * zoom)
        let clampedX = min(maxMeetX, max(minMeetX, deskSpot.x))
        let minMeetY = screenRect.minY + 46.0 * zoom
        let maxMeetY = screenRect.maxY - 125.0 * zoom
        let clampedY = min(maxMeetY, max(minMeetY, deskSpot.y))
        self.meetCenter = CGPoint(x: clampedX, y: clampedY)

        // Incoming meets on the entry side; outgoing stands slightly to the exit side.
        self.inMeetX = clampedX - dir * (faceGap * 0.52)
        self.outMeetX = clampedX + dir * (faceGap * 0.48)
        self.enterStartX = self.inMeetX - dir * travelDist
        self.exitEndX = self.outMeetX + dir * travelDist

        switch scenario {
        case .bicker:
            self.duration = 5.35
            let inOpeners = ["到点了！该我上工！", "下班！把工位让出来！", "换班啦，快挪窝！"]
            let outReplies = ["我就摸一下鱼！", "急啥，还没摸够呢！", "好好好，凶什么凶！"]
            let outExits = ["这破班就上到这！", "行吧，下班溜了！", "让给你，拜拜！"]
            let inEnds = ["\(incoming.selfPronoun)接班！", "工位归我啦~", "正式上岗！"]
            self.inLine1 = inOpeners.randomElement()!
            self.outLine1 = outReplies.randomElement()!
            self.inLine2 = "快走快走！"
            self.outLine2 = outExits.randomElement()!
            self.inTakeoverLine = inEnds.randomElement()!
            self.voiceCues = [
                ShiftVoiceCue(time: 1.25, isIncoming: true),
                ShiftVoiceCue(time: 1.95, isIncoming: false),
                ShiftVoiceCue(time: 2.65, isIncoming: true),
                ShiftVoiceCue(time: 4.82, isIncoming: true)
            ]

        case .friendly:
            self.duration = 4.65
            let inOpeners = ["辛苦啦，我来接班~", "前辈休息，交给我！", "来替你上工咯~"]
            let outReplies = ["主人就拜托你啦！", "摸鱼开心，拜拜~", "太好啦，下班咯！"]
            let outExits = ["拜拜，我去玩啦~", "先溜去吃零食~", "明天见！"]
            let inEnds = ["开工开工！", "\(incoming.selfPronoun)在线陪工~", "随时待命！"]
            self.inLine1 = inOpeners.randomElement()!
            self.outLine1 = outReplies.randomElement()!
            self.inLine2 = "包在我身上！"
            self.outLine2 = outExits.randomElement()!
            self.inTakeoverLine = inEnds.randomElement()!
            self.voiceCues = [
                ShiftVoiceCue(time: 1.18, isIncoming: true),
                ShiftVoiceCue(time: 1.92, isIncoming: false),
                ShiftVoiceCue(time: 4.18, isIncoming: true)
            ]

        case .nudge:
            self.duration = 4.65
            let inOpeners = ["醒醒！换班啦！", "别睡啦，下班打卡！", "戳戳，该交班咯！"]
            let outReplies = ["啊？已经下班了？！", "呼啊…这就让位！", "吓我一跳！"]
            let outExits = ["去补觉咯~", "回家躺平啦~", "困死，先撤！"]
            let inEnds = ["精神满满上岗！", "\(incoming.selfPronoun)值班中~", "换我守着主人！"]
            self.inLine1 = inOpeners.randomElement()!
            self.outLine1 = outReplies.randomElement()!
            self.inLine2 = "快去睡大觉吧~"
            self.outLine2 = outExits.randomElement()!
            self.inTakeoverLine = inEnds.randomElement()!
            self.voiceCues = [
                ShiftVoiceCue(time: 1.22, isIncoming: true),
                ShiftVoiceCue(time: 1.88, isIncoming: false),
                ShiftVoiceCue(time: 4.18, isIncoming: true)
            ]
        }
    }

    func shiftClock(by delta: Double) {
        pausedOffset += delta
    }

    func elapsed(at clock: Double) -> Double {
        max(0, clock - startTime - pausedOffset)
    }

    func consumeVoiceCues(at clock: Double) -> [VoicePet] {
        let t = elapsed(at: clock)
        var due = [VoicePet]()
        for (idx, cue) in voiceCues.enumerated() where !triggeredCues.contains(idx) && t >= cue.time {
            triggeredCues.insert(idx)
            due.append(cue.isIncoming ? incoming.voicePet : outgoing.voicePet)
        }
        return due
    }

    private static func smooth(_ x: Double) -> Double {
        let u = min(1, max(0, x))
        return u * u * (3 - 2 * u)
    }

    private static func mix(_ a: Double, _ b: Double, _ u: Double) -> Double {
        a + (b - a) * u
    }

    private static func pulse(_ t: Double, _ start: Double, _ rise: Double, _ hold: Double, _ fall: Double) -> Double {
        smooth((t - start) / rise) * (1 - smooth((t - (start + rise + hold)) / fall))
    }

    func sample(at clock: Double) -> ShiftChangeFrame {
        let t = elapsed(at: clock)
        switch scenario {
        case .bicker: return sampleBicker(t: t, clock: clock)
        case .friendly: return sampleFriendly(t: t, clock: clock)
        case .nudge: return sampleNudge(t: t, clock: clock)
        }
    }

    // MARK: - Scenario 1: Bicker / Standoff (Video-inspired!)
    private func sampleBicker(t: Double, clock: Double) -> ShiftChangeFrame {
        let dir: Double = enterFromLeft ? 1.0 : -1.0 // incoming faces dir, outgoing faces -dir during standoff
        let inFactor = zoom * incoming.slot.ratio
        let outFactor = zoom * outgoing.slot.ratio

        // Timings
        let arriveEnd = 1.08
        let clashEnd = 3.28
        let exitEnd = 4.42
        let settleEnd = duration

        // --- INCOMING ---
        var inPos = CGPoint(x: inMeetX, y: meetCenter.y)
        var inPose = Pose(t: clock + 0.37)
        inPose.suppressCallBubble = true
        var inAlpha = 1.0
        var inVis = ShiftOverlayVisual()

        // --- OUTGOING ---
        var outPos = CGPoint(x: deskSpot.x, y: deskSpot.y)
        var outPose = Pose(t: clock)
        outPose.suppressCallBubble = true
        var outAlpha = 1.0
        var outVis = ShiftOverlayVisual()

        if t < arriveEnd {
            let u = Self.smooth(t / arriveEnd)
            inPos.x = Self.mix(enterStartX, inMeetX, u)
            inPos.y = meetCenter.y
            inAlpha = Self.smooth(t / 0.28)
            inPose.walk = u < 0.92 ? 0.88 : Self.mix(0.88, 0.2, (u - 0.92) / 0.08)
            inPose.run = u < 0.72 ? 0.35 : 0
            inPose.stride = (t * (incoming.isDog ? 10.6 : 12.2)).truncatingRemainder(dividingBy: 2 * .pi)
            inPose.heading = dir * 1.46

            // Outgoing sits at deskSpot, notices newcomer at 0.52s and shifts slightly to outMeetX.
            let notice = Self.smooth((t - 0.50) / 0.48)
            outPos.x = Self.mix(deskSpot.x, outMeetX, notice)
            outPos.y = Self.mix(deskSpot.y, meetCenter.y, notice)
            outPose.heading = Self.mix(finalSide * 0.75, -dir * 1.38, notice)
            outPose.watch = -dir * 0.58 * notice
            outPose.walk = notice > 0.12 && notice < 0.88 ? 0.42 * sin(notice * .pi) : 0
            outPose.stride = (t * 9.5).truncatingRemainder(dividingBy: 2 * .pi)
        } else if t < clashEnd {
            let ct = t - arriveEnd // 0 .. 2.20
            let lean = Self.smooth(ct / 0.22) * (1 - Self.smooth((ct - 1.92) / 0.25))
            let closeOffset = 10.0 * zoom * lean
            let tremor = sin(ct * 26.0) * 1.6 * zoom * lean

            inPos = CGPoint(x: inMeetX + dir * closeOffset + tremor, y: meetCenter.y)
            outPos = CGPoint(x: outMeetX - dir * closeOffset - tremor, y: meetCenter.y)

            // Keep both pets strictly side-facing nose-to-nose throughout the argument!
            // Alternate tense low crouch (.crouch) and arched glaring (.pin) with subtle vibration.
            if ct < 0.78 {
                // Incoming leans in glaring & arguing first
                inPose.heading = dir * 1.48
                if ct > 0.12 && ct < 0.62 {
                    inPose.huntCell = 6 // arched pin/glare forward
                    inPose.huntSide = dir
                    inPos.x += dir * 4.0 * zoom
                } else {
                    inPose.duck = 0.75 // low tense crouch glare
                }
                outPose.heading = -dir * 1.48
                outPose.duck = 0.75 // low crouch glare back
            } else if ct < 1.52 {
                // Outgoing glares back & bickers nose-to-nose!
                inPose.heading = dir * 1.48
                inPose.duck = 0.75

                outPose.heading = -dir * 1.48
                if ct > 0.84 && ct < 1.38 {
                    outPose.huntCell = 6 // arched glare forward
                    outPose.huntSide = -dir
                    outPos.x -= dir * 4.0 * zoom
                } else {
                    outPose.duck = 0.75
                }
            } else {
                // Climax: incoming raises paw (.paw) & swats horizontally (.bat) toward outgoing!
                let swatT = ct - 1.52 // 0 .. 0.68
                inPose.heading = dir * 1.48
                if swatT < 0.18 {
                    inPose.huntCell = 2 // paw windup
                } else if swatT < 0.48 {
                    inPose.huntCell = 9 // horizontal bat swat toward peer!
                    inPos.x += dir * 8.0 * zoom
                } else {
                    inPose.huntCell = 0 // firm stance watching
                }
                inPose.huntSide = dir

                // Outgoing recoils in surprise, then prepares to march off
                let recoil = Self.smooth((swatT - 0.16) / 0.14)
                outPos.x = outMeetX + dir * (16.0 * zoom * recoil)
                outPos.y = meetCenter.y + 7.0 * zoom * sin(min(1, max(0, (swatT - 0.16) / 0.30)) * .pi)
                outPose.heading = -dir * 1.48
                outPose.huntCell = swatT > 0.16 && swatT < 0.46 ? 8 : 0 // surprised up -> firm down
                outPose.huntSide = -dir
            }

            // Bubbles & angry comic marks
            let inB1 = Self.pulse(ct, 0.06, 0.14, 0.62, 0.14)
            let inB2 = Self.pulse(ct, 1.46, 0.12, 0.56, 0.14)
            if inB2 > inB1 && inB2 > 0.02 {
                inVis.bubbleText = inLine2
                inVis.bubbleAlpha = inB2
                inVis.bubbleTint = 0xb73b58
            } else if inB1 > 0.02 {
                inVis.bubbleText = inLine1
                inVis.bubbleAlpha = inB1
                inVis.bubbleTint = 0xb73b58
            }

            let outB1 = Self.pulse(ct, 0.72, 0.14, 0.68, 0.14)
            if outB1 > 0.02 {
                outVis.bubbleText = outLine1
                outVis.bubbleAlpha = outB1
                outVis.bubbleTint = 0x9c4a24
            }

            // Comic anger veins on both during standoff, spark on swat!
            if ct > 1.66 && ct < 2.08 {
                inVis.mark = .spark
                inVis.markAlpha = Self.pulse(ct, 1.66, 0.06, 0.22, 0.14)
                inVis.markSide = dir
                inVis.markPulse = ct * 14
                outVis.mark = .exclaim
                outVis.markAlpha = Self.pulse(ct, 1.68, 0.06, 0.28, 0.14)
                outVis.markSide = -dir
                outVis.markPulse = ct * 12
            } else {
                inVis.mark = .anger
                inVis.markAlpha = Self.pulse(ct, 0.08, 0.16, 1.38, 0.18)
                inVis.markSide = -dir
                inVis.markPulse = ct * 9

                outVis.mark = .anger
                outVis.markAlpha = Self.pulse(ct, 0.42, 0.16, 1.05, 0.18)
                outVis.markSide = dir
                outVis.markPulse = ct * 9 + 1.5
            }
        } else if t < exitEnd {
            let et = t - clashEnd // 0 .. 1.14
            let u = Self.smooth(et / (exitEnd - clashEnd))

            // Outgoing turns around huffily and marches off to the exit side
            outPos.x = Self.mix(outMeetX + dir * 16.0 * zoom, exitEndX, u)
            outPos.y = meetCenter.y
            outAlpha = 1 - Self.smooth((u - 0.68) / 0.32)
            outPose.walk = 0.92
            outPose.run = 0.28
            outPose.stride = (et * (outgoing.isDog ? 11.2 : 12.6)).truncatingRemainder(dividingBy: 2 * .pi)
            outPose.heading = dir * 1.46 // walking away in exit direction

            let exitBubble = Self.pulse(et, 0.04, 0.14, 0.68, 0.22)
            if exitBubble > 0.02 {
                outVis.bubbleText = outLine2
                outVis.bubbleAlpha = exitBubble
                outVis.bubbleTint = 0x5c4751
            }
            outVis.mark = .sweat
            outVis.markAlpha = exitBubble * 0.9
            outVis.markSide = -dir
            outVis.markPulse = et * 8

            // Incoming watches outgoing leave smugly
            inPos = CGPoint(x: inMeetX, y: meetCenter.y)
            inPose.heading = dir * 1.22
            inPose.watch = dir * 0.52
        } else {
            // Phase 4: Incoming steps smoothly to exact deskSpot, sits down, waves/announces takeover
            let st = t - exitEnd
            let total = max(0.2, settleEnd - exitEnd)
            let walkDur = total * 0.56
            let u = Self.smooth(st / walkDur)

            outPos = CGPoint(x: exitEndX, y: meetCenter.y)
            outAlpha = 0

            inPos.x = Self.mix(inMeetX, deskSpot.x, u)
            inPos.y = Self.mix(meetCenter.y, deskSpot.y, u)
            if st < walkDur {
                let travelDir = deskSpot.x >= inMeetX ? 1.0 : -1.0
                inPose.walk = sin(u * .pi) * 0.85
                inPose.stride = (st * 11.0).truncatingRemainder(dividingBy: 2 * .pi)
                inPose.heading = Self.mix(travelDir * 1.4, finalSide * 0.85, u)
            } else {
                let sitT = (st - walkDur) / max(0.05, total - walkDur)
                inPose.heading = finalSide * 0.85
                inPose.tap = Self.pulse(sitT, 0.08, 0.20, 0.36, 0.28)
                inPose.raised = finalSide
            }

            let takeBubble = Self.pulse(st, walkDur * 0.65, 0.12, 0.45, 0.16)
            if takeBubble > 0.02 {
                inVis.bubbleText = inTakeoverLine
                inVis.bubbleAlpha = takeBubble
                inVis.bubbleTint = 0x35242b
            }
        }

        let outFrame = ShiftActorFrame(pos: outPos, pose: outPose, alpha: outAlpha, factor: outFactor, visual: outVis, depth: 0)
        let inFrame = ShiftActorFrame(pos: inPos, pose: inPose, alpha: inAlpha, factor: inFactor, visual: inVis, depth: 1)
        return ShiftChangeFrame(outgoing: outFrame, incoming: inFrame, finished: t >= duration)
    }

    // MARK: - Scenario 2: Friendly Nose-Boop & High-Five Handoff
    private func sampleFriendly(t: Double, clock: Double) -> ShiftChangeFrame {
        let dir: Double = enterFromLeft ? 1.0 : -1.0
        let inFactor = zoom * incoming.slot.ratio
        let outFactor = zoom * outgoing.slot.ratio

        let arriveEnd = 1.02
        let greetEnd = 2.68
        let exitEnd = 3.80
        let settleEnd = duration

        var inPos = CGPoint(x: inMeetX, y: meetCenter.y)
        var inPose = Pose(t: clock + 0.37)
        inPose.suppressCallBubble = true
        var inAlpha = 1.0
        var inVis = ShiftOverlayVisual()

        var outPos = CGPoint(x: deskSpot.x, y: deskSpot.y)
        var outPose = Pose(t: clock)
        outPose.suppressCallBubble = true
        var outAlpha = 1.0
        var outVis = ShiftOverlayVisual()

        if t < arriveEnd {
            let u = Self.smooth(t / arriveEnd)
            inPos.x = Self.mix(enterStartX, inMeetX, u)
            inPos.y = meetCenter.y
            inAlpha = Self.smooth(t / 0.28)
            inPose.walk = u < 0.90 ? 0.85 : Self.mix(0.85, 0.15, (u - 0.90) / 0.10)
            inPose.stride = (t * (incoming.isDog ? 10.2 : 11.4)).truncatingRemainder(dividingBy: 2 * .pi)
            inPose.heading = dir * 1.44

            let notice = Self.smooth((t - 0.42) / 0.52)
            outPos.x = Self.mix(deskSpot.x, outMeetX, notice)
            outPos.y = Self.mix(deskSpot.y, meetCenter.y, notice)
            outPose.heading = Self.mix(finalSide * 0.78, -dir * 1.25, notice)
            outPose.watch = -dir * 0.52 * notice
            outPose.walk = notice > 0.12 && notice < 0.88 ? 0.38 * sin(notice * .pi) : 0
            outPose.stride = (t * 9.0).truncatingRemainder(dividingBy: 2 * .pi)
        } else if t < greetEnd {
            let gt = t - arriveEnd // 0 .. 1.66
            let nuzzle = Self.pulse(gt, 0.04, 0.24, 0.62, 0.24)
            let close = 12.0 * zoom * nuzzle
            inPos = CGPoint(x: inMeetX + dir * close, y: meetCenter.y)
            outPos = CGPoint(x: outMeetX - dir * close, y: meetCenter.y)

            inPose.heading = dir * 1.42
            outPose.heading = -dir * 1.42

            if gt < 0.92 {
                // Nose sniff / nuzzle face-to-face!
                inPose.huntCell = 7 // sniff
                inPose.huntSide = dir
                outPose.huntCell = 7 // sniff
                outPose.huntSide = -dir
            } else {
                // Side-facing mutual paw high-five (.bat) while keeping eye contact!
                inPose.huntCell = gt < 1.08 ? 2 : 9 // paw lift -> gentle high-five
                inPose.huntSide = dir
                outPose.huntCell = gt < 1.08 ? 2 : 9
                outPose.huntSide = -dir
            }

            let inB = Self.pulse(gt, 0.06, 0.14, 0.66, 0.14)
            if inB > 0.02 {
                inVis.bubbleText = inLine1
                inVis.bubbleAlpha = inB
                inVis.bubbleTint = 0x2f7d65
            }
            let outB = Self.pulse(gt, 0.76, 0.14, 0.68, 0.16)
            if outB > 0.02 {
                outVis.bubbleText = outLine1
                outVis.bubbleAlpha = outB
                outVis.bubbleTint = 0x2f7d65
            }

            let heartA = Self.pulse(gt, 0.18, 0.18, 1.05, 0.25)
            inVis.mark = .heart
            inVis.markAlpha = heartA
            inVis.markSide = dir
            inVis.markPulse = gt * 7

            outVis.mark = .heart
            outVis.markAlpha = heartA * 0.95
            outVis.markSide = -dir
            outVis.markPulse = gt * 7 + 1.2
        } else if t < exitEnd {
            let et = t - greetEnd
            let u = Self.smooth(et / (exitEnd - greetEnd))
            outPos.x = Self.mix(outMeetX, exitEndX, u)
            outPos.y = meetCenter.y
            outAlpha = 1 - Self.smooth((u - 0.66) / 0.34)
            outPose.walk = 0.85
            outPose.stride = (et * 10.6).truncatingRemainder(dividingBy: 2 * .pi)
            outPose.heading = dir * 1.44

            let bye = Self.pulse(et, 0.04, 0.12, 0.62, 0.20)
            if bye > 0.02 {
                outVis.bubbleText = outLine2
                outVis.bubbleAlpha = bye
                outVis.bubbleTint = 0x5c4751
            }

            inPos = CGPoint(x: inMeetX, y: meetCenter.y)
            inPose.heading = dir * 1.38
            inPose.huntCell = et < 0.52 ? 9 : 8 // side wave goodbye -> watch leave
            inPose.huntSide = dir
        } else {
            let st = t - exitEnd
            let total = max(0.2, settleEnd - exitEnd)
            let walkDur = total * 0.56
            let u = Self.smooth(st / walkDur)

            outPos = CGPoint(x: exitEndX, y: meetCenter.y)
            outAlpha = 0

            inPos.x = Self.mix(inMeetX, deskSpot.x, u)
            inPos.y = Self.mix(meetCenter.y, deskSpot.y, u)
            if st < walkDur {
                let travelDir = deskSpot.x >= inMeetX ? 1.0 : -1.0
                inPose.walk = sin(u * .pi) * 0.82
                inPose.stride = (st * 10.8).truncatingRemainder(dividingBy: 2 * .pi)
                inPose.heading = Self.mix(travelDir * 1.38, finalSide * 0.85, u)
            } else {
                let sitT = (st - walkDur) / max(0.05, total - walkDur)
                inPose.heading = finalSide * 0.85
                inPose.tap = Self.pulse(sitT, 0.08, 0.18, 0.36, 0.26)
                inPose.raised = finalSide
            }

            let takeB = Self.pulse(st, walkDur * 0.6, 0.12, 0.44, 0.16)
            if takeB > 0.02 {
                inVis.bubbleText = inTakeoverLine
                inVis.bubbleAlpha = takeB
                inVis.bubbleTint = 0x2f7d65
            }
        }

        let outFrame = ShiftActorFrame(pos: outPos, pose: outPose, alpha: outAlpha, factor: outFactor, visual: outVis, depth: 0)
        let inFrame = ShiftActorFrame(pos: inPos, pose: inPose, alpha: inAlpha, factor: inFactor, visual: inVis, depth: 1)
        return ShiftChangeFrame(outgoing: outFrame, incoming: inFrame, finished: t >= duration)
    }

    // MARK: - Scenario 3: Nudge Awake to Clock Out
    private func sampleNudge(t: Double, clock: Double) -> ShiftChangeFrame {
        let dir: Double = enterFromLeft ? 1.0 : -1.0
        let inFactor = zoom * incoming.slot.ratio
        let outFactor = zoom * outgoing.slot.ratio

        let arriveEnd = 1.00
        let wakeEnd = 2.68
        let exitEnd = 3.82
        let settleEnd = duration

        var inPos = CGPoint(x: inMeetX, y: meetCenter.y)
        var inPose = Pose(t: clock + 0.37)
        inPose.suppressCallBubble = true
        var inAlpha = 1.0
        var inVis = ShiftOverlayVisual()

        var outPos = CGPoint(x: outMeetX, y: meetCenter.y)
        var outPose = Pose(t: clock)
        outPose.suppressCallBubble = true
        var outAlpha = 1.0
        var outVis = ShiftOverlayVisual()

        if t < arriveEnd {
            let u = Self.smooth(t / arriveEnd)
            inPos.x = Self.mix(enterStartX, inMeetX, u)
            inPos.y = meetCenter.y
            inAlpha = Self.smooth(t / 0.25)
            inPose.walk = 0.94
            inPose.run = u < 0.78 ? 0.65 : 0.15
            inPose.stride = (t * (incoming.isDog ? 11.4 : 13.0)).truncatingRemainder(dividingBy: 2 * .pi)
            inPose.heading = dir * 1.46

            // Outgoing is peacefully dozing off on shift!
            let slide = Self.smooth(t / 0.35)
            outPos.x = Self.mix(deskSpot.x, outMeetX, slide)
            outPos.y = Self.mix(deskSpot.y, meetCenter.y, slide)
            outPose.nap = 0.94
            outPose.sleepMark = 1.0
            outPose.heading = -dir * 1.15
        } else if t < wakeEnd {
            let wt = t - arriveEnd // 0 .. 1.68
            inPose.heading = dir * 1.48
            outPose.heading = -dir * 1.42

            if wt < 0.62 {
                // Incoming gently pats sleeping outgoing (.paw -> .bat)!
                inPos = CGPoint(x: inMeetX + dir * 10.0 * zoom, y: meetCenter.y)
                let tapCycle = (wt * 3.4).truncatingRemainder(dividingBy: 1.0)
                inPose.huntCell = tapCycle < 0.5 ? 2 : 9 // paw -> gentle horizontal pat
                inPose.huntSide = dir

                // Outgoing wakes with a start at 0.38s!
                if wt < 0.38 {
                    outPose.nap = 0.92
                    outPose.sleepMark = 1 - Self.smooth((wt - 0.22) / 0.14)
                } else {
                    let hop = sin(min(1, (wt - 0.38) / 0.26) * .pi)
                    outPos.y = meetCenter.y + 16.0 * zoom * hop
                    outPose.huntCell = 8 // startled up!
                    outPose.huntSide = -dir
                }
            } else {
                // Outgoing stretches awake cleanly (.bow -> .stand) without flashing front-facing sit!
                inPos = CGPoint(x: inMeetX, y: meetCenter.y)
                inPose.watch = dir * 0.48
                if wt > 1.18 {
                    inPose.huntCell = 9 // cheerful side-facing gesture
                    inPose.huntSide = dir
                }

                outPos = CGPoint(x: outMeetX + dir * 6.0 * zoom, y: meetCenter.y)
                if wt < 1.32 {
                    outPose.stretch = 0.85 // big relaxed stretch (.bow)
                } else {
                    outPose.stretch = 0.35 // smooth rise to .stand before walking off
                }
            }

            let inB = Self.pulse(wt, 0.04, 0.12, 0.62, 0.14)
            if inB > 0.02 {
                inVis.bubbleText = inLine1
                inVis.bubbleAlpha = inB
                inVis.bubbleTint = 0xcf721c
            }
            let outB = Self.pulse(wt, 0.48, 0.12, 0.88, 0.16)
            if outB > 0.02 {
                outVis.bubbleText = outLine1
                outVis.bubbleAlpha = outB
                outVis.bubbleTint = 0x35242b
            }

            if wt > 0.18 && wt < 0.56 {
                inVis.mark = .spark
                inVis.markAlpha = Self.pulse(wt, 0.18, 0.06, 0.22, 0.10)
                inVis.markSide = dir
                inVis.markPulse = wt * 14
            }
            if wt > 0.36 && wt < 0.96 {
                outVis.mark = .exclaim
                outVis.markAlpha = Self.pulse(wt, 0.36, 0.06, 0.38, 0.16)
                outVis.markSide = -dir
                outVis.markPulse = wt * 12
            }
        } else if t < exitEnd {
            let et = t - wakeEnd
            let u = Self.smooth(et / (exitEnd - wakeEnd))
            outPos.x = Self.mix(outMeetX + dir * 6.0 * zoom, exitEndX, u)
            outPos.y = meetCenter.y
            outAlpha = 1 - Self.smooth((u - 0.66) / 0.34)
            outPose.walk = 0.78
            outPose.stride = (et * 9.2).truncatingRemainder(dividingBy: 2 * .pi)
            outPose.heading = dir * 1.44

            let bye = Self.pulse(et, 0.04, 0.12, 0.65, 0.20)
            if bye > 0.02 {
                outVis.bubbleText = outLine2
                outVis.bubbleAlpha = bye
                outVis.bubbleTint = 0x5c4751
            }

            inPos = CGPoint(x: inMeetX, y: meetCenter.y)
            inPose.heading = dir * 1.18
            inPose.watch = dir * 0.45
        } else {
            let st = t - exitEnd
            let total = max(0.2, settleEnd - exitEnd)
            let walkDur = total * 0.55
            let u = Self.smooth(st / walkDur)

            outPos = CGPoint(x: exitEndX, y: meetCenter.y)
            outAlpha = 0

            inPos.x = Self.mix(inMeetX, deskSpot.x, u)
            inPos.y = Self.mix(meetCenter.y, deskSpot.y, u)
            if st < walkDur {
                let travelDir = deskSpot.x >= inMeetX ? 1.0 : -1.0
                inPose.walk = sin(u * .pi) * 0.86
                inPose.stride = (st * 11.2).truncatingRemainder(dividingBy: 2 * .pi)
                inPose.heading = Self.mix(travelDir * 1.4, finalSide * 0.85, u)
            } else {
                let sitT = (st - walkDur) / max(0.05, total - walkDur)
                inPose.heading = finalSide * 0.85
                inPose.tap = Self.pulse(sitT, 0.08, 0.18, 0.36, 0.26)
                inPose.raised = finalSide
            }

            let takeB = Self.pulse(st, walkDur * 0.6, 0.12, 0.44, 0.16)
            if takeB > 0.02 {
                inVis.bubbleText = inTakeoverLine
                inVis.bubbleAlpha = takeB
                inVis.bubbleTint = 0x2f7d65
            }
        }

        let outFrame = ShiftActorFrame(pos: outPos, pose: outPose, alpha: outAlpha, factor: outFactor, visual: outVis, depth: 0)
        let inFrame = ShiftActorFrame(pos: inPos, pose: inPose, alpha: inAlpha, factor: inFactor, visual: inVis, depth: 1)
        return ShiftChangeFrame(outgoing: outFrame, incoming: inFrame, finished: t >= duration)
    }
}

// MARK: - Crisp Comic Effects & Speech Bubbles for Shift Change
enum ShiftOverlayRenderer {
    /// Draw comic emotion mark (in scaled sprite coordinates) and readable speech bubble (in unscaled panel coordinates).
    static func drawMark(_ visual: ShiftOverlayVisual, pet: Pet) {
        let alpha = visual.markAlpha
        guard visual.mark != .none, alpha > 0.02 else { return }
        let s = visual.markSide >= 0 ? 1.0 : -1.0
        let bob = sin(visual.markPulse) * 2.2
        let pop = 0.88 + 0.14 * sin(visual.markPulse * 1.1)

        switch visual.mark {
        case .none:
            break
        case .anger:
            // Classic manga popping cross-vein mark (💢)
            let x = s * (pet.dog ? 34.0 : 30.0)
            let y = (pet.dog ? -54.0 : -46.0) + bob
            saved {
                translate(x, y)
                scale(pop, pop)
                let stroke = { (color: C, width: Double) in
                    color.setStroke()
                    for angle in [0.0, Double.pi / 2, Double.pi, 3 * Double.pi / 2] {
                        saved {
                            NSGraphicsContext.current!.cgContext.rotate(by: angle + 0.28)
                            let p = NSBezierPath()
                            p.move(to: CGPoint(x: 3.5, y: 10.5))
                            p.curve(to: CGPoint(x: 10.5, y: 3.5),
                                    controlPoint1: CGPoint(x: 3.5, y: 4.0),
                                    controlPoint2: CGPoint(x: 4.0, y: 3.5))
                            p.lineWidth = width
                            p.lineCapStyle = .round
                            p.stroke()
                        }
                    }
                }
                stroke(.white.withAlphaComponent(alpha), 5.6)
                stroke(rgb(0xe84855).withAlphaComponent(alpha), 2.5)
            }
        case .heart:
            let x = s * 32.0
            let y = -48.0 - 4.0 * alpha + bob
            saved {
                translate(x, y)
                scale(pop * 0.92, pop * 0.92)
                NSGraphicsContext.current!.cgContext.rotate(by: s * 0.16)
                let h = NSBezierPath()
                h.move(to: CGPoint(x: 0, y: 8))
                h.curve(to: CGPoint(x: 0, y: -5), controlPoint1: CGPoint(x: -17, y: -4), controlPoint2: CGPoint(x: -6, y: -14))
                h.curve(to: CGPoint(x: 0, y: 8), controlPoint1: CGPoint(x: 6, y: -14), controlPoint2: CGPoint(x: 17, y: -4))
                h.close()
                fill(h, .white.withAlphaComponent(alpha), .white.withAlphaComponent(alpha), 4.0)
                fill(h, rgb(0xff677e).withAlphaComponent(alpha), rgb(0xb73b58).withAlphaComponent(alpha), 1.4)
                fill(oval(-3.5, -3.5, 3.2, 2.5), .white.withAlphaComponent(alpha * 0.9))
            }
        case .exclaim:
            let x = s * 28.0
            let y = -56.0 + bob
            saved {
                translate(x, y)
                scale(pop * 1.05, pop * 1.05)
                NSGraphicsContext.current!.cgContext.rotate(by: s * 0.14)
                let bar = NSBezierPath(roundedRect: NSRect(x: -3.0, y: -12, width: 6.0, height: 15), xRadius: 3, yRadius: 3)
                let dot = oval(0, 8.5, 6.2, 6.2)
                fill(bar, .white.withAlphaComponent(alpha), .white.withAlphaComponent(alpha), 4.2)
                fill(dot, .white.withAlphaComponent(alpha), .white.withAlphaComponent(alpha), 4.2)
                fill(bar, rgb(0xffbf2f).withAlphaComponent(alpha), rgb(0xc45e16).withAlphaComponent(alpha), 1.4)
                fill(dot, rgb(0xffbf2f).withAlphaComponent(alpha), rgb(0xc45e16).withAlphaComponent(alpha), 1.4)
            }
        case .spark:
            let x = s * (pet.dog ? 46.0 : 40.0)
            let y = -8.0 + bob
            saved {
                translate(x, y)
                scale(pop * 1.15, pop * 1.15)
                for i in 0..<5 {
                    let a = Double(i) * (2 * Double.pi / 5) + visual.markPulse * 0.12
                    let line = NSBezierPath()
                    line.move(to: CGPoint(x: cos(a) * 5, y: sin(a) * 5))
                    line.line(to: CGPoint(x: cos(a) * 14, y: sin(a) * 14))
                    fill(line, nil, .white.withAlphaComponent(alpha), 4.6)
                    fill(line, nil, rgb(0xffb82e).withAlphaComponent(alpha), 2.0)
                }
            }
        case .sweat:
            let x = s * 32.0
            let y = -44.0 + abs(bob) * 1.4
            saved {
                translate(x, y)
                let drop = NSBezierPath()
                drop.move(to: CGPoint(x: 0, y: -10))
                drop.curve(to: CGPoint(x: 0, y: 8), controlPoint1: CGPoint(x: -9, y: 1), controlPoint2: CGPoint(x: -6, y: 8))
                drop.curve(to: CGPoint(x: 0, y: -10), controlPoint1: CGPoint(x: 6, y: 8), controlPoint2: CGPoint(x: 9, y: 1))
                drop.close()
                fill(drop, .white.withAlphaComponent(alpha), .white.withAlphaComponent(alpha), 3.8)
                fill(drop, rgb(0x7cc8ff).withAlphaComponent(alpha), rgb(0x2b7cb3).withAlphaComponent(alpha), 1.3)
            }
        }
    }

    /// Draw a crisp unscaled speech pill above the pet inside the Sprite's flipped coordinate space.
    static func drawBubble(_ visual: ShiftOverlayVisual, in bounds: NSRect, factor: Double) {
        guard let text = visual.bubbleText, !text.isEmpty, visual.bubbleAlpha > 0.02 else { return }
        let alpha = visual.bubbleAlpha
        let font = NSFont.systemFont(ofSize: 11.5, weight: .bold)
        let fg = rgb(visual.bubbleTint).withAlphaComponent(alpha)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: fg]
        let nsText = text as NSString
        let textSize = nsText.size(withAttributes: attrs)

        let padX: CGFloat = 10
        let padY: CGFloat = 5
        let pillW = min(bounds.width - 12, textSize.width + padX * 2)
        let pillH = textSize.height + padY * 2

        // Position right above the pet's head regardless of zoom level.
        let headTop = bounds.midY - CGFloat(56.0 * factor)
        let floatLift = CGFloat((1 - alpha) * 5.0)
        let pillY = max(8, headTop - pillH - 12 + floatLift)
        let pillX = bounds.midX - pillW / 2
        let rect = NSRect(x: pillX, y: pillY, width: pillW, height: pillH)

        let bg = NSColor(srgbRed: 1.0, green: 0.985, blue: 0.955, alpha: 0.96 * alpha)
        let border = rgb(0x35242b).withAlphaComponent(0.82 * alpha)

        // Subtle drop shadow + crisp pill + pointer tail
        saved {
            let shadow = NSShadow()
            shadow.shadowOffset = NSSize(width: 0, height: -2)
            shadow.shadowBlurRadius = 6
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.18 * alpha)
            shadow.set()

            let pill = NSBezierPath(roundedRect: rect, xRadius: pillH / 2, yRadius: pillH / 2)
            fill(pill, bg, border, 1.5)
        }

        // Little triangular speech tail pointing down toward the pet
        let tail = NSBezierPath()
        let tx = bounds.midX
        let ty = rect.maxY - 0.8
        tail.move(to: CGPoint(x: tx - 5, y: ty))
        tail.line(to: CGPoint(x: tx, y: ty + 6))
        tail.line(to: CGPoint(x: tx + 5, y: ty))
        tail.close()
        fill(tail, bg)
        let tailEdge = NSBezierPath()
        tailEdge.move(to: CGPoint(x: tx - 5, y: ty + 0.5))
        tailEdge.line(to: CGPoint(x: tx, y: ty + 6))
        tailEdge.line(to: CGPoint(x: tx + 5, y: ty + 0.5))
        fill(tailEdge, nil, border, 1.4)

        let drawRect = NSRect(
            x: rect.midX - textSize.width / 2,
            y: rect.midY - textSize.height / 2,
            width: textSize.width,
            height: textSize.height
        )
        nsText.draw(in: drawRect, withAttributes: attrs)
    }
}
