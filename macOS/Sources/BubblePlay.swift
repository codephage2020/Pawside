import AppKit

// Give the existing pounce solver a drifting, buoyant target. A stationary
// pointer gets a short volley, then a rest until the next deliberate movement.
struct BubblePlay {
    private var aim: CGPoint?
    private var anchor: CGPoint?
    private var born: Double
    private var popped: Double?
    private var burst: ToyFrame?
    private var seat = 0
    private var volley = 0
    private(set) var score = 0
    private let reduced: Bool

    init(start: Double, reduced: Bool) {
        born = start
        self.reduced = reduced
    }

    mutating func sample(_ chase: inout MousePlay, t: Double, dt: Double, cursor: CGPoint,
                         visible: CGRect, zoom z: Double, clicked: Bool)
        -> (pets: [StagePet], toy: ToyFrame?, caught: Pet?) {
        let origin = anchor ?? cursor
        if anchor == nil || clicked || hypot(cursor.x - origin.x, cursor.y - origin.y) > max(16, 38*z) {
            anchor = cursor
            volley = 0
        }
        if let hit = popped, t - hit >= 0.55, volley < 3 {
            seat = (seat + 1) % 3
            born = t
            popped = nil
            burst = nil
        }
        let age = max(0, t - born)
        let moving = popped == nil
        let breeze = reduced ? 0 : 11 * sin(2.1 * age)
        let drift = reduced ? 0 : 65 * (1 - exp(-age * 4.5))
        let side = [59.0, -94, 116][seat]
        let target = CGPoint(x: cursor.x + (side + breeze) * z,
                             y: cursor.y + (20.0 + drift + 15*Double(seat)) * z)
        var point = aim ?? target
        if moving {
            let blend = reduced ? 1 : 1 - exp(-min(0.09, dt) * 11)
            point.x += blend * (target.x - point.x)
            point.y += blend * (target.y - point.y)
            aim = point
        }
        let state = chase.sample(t:t, dt:dt, cursor:point, visible:visible, zoom:z, clicked:moving && clicked)
        if state.caught != nil && moving {
            burst = state.toy
            popped = t
            volley += 1
            score += 1
        }
        let expired = popped.map { t - $0 >= 0.55 } ?? false
        return (state.pets, expired ? nil : (burst ?? state.toy), moving ? state.caught : nil)
    }

    func draw(clock t: Double, lift: Double) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: 0, y: -16 - lift)
        if let popped {
            let u = min(1, max(0, (t - popped) / 0.55))
            let expansion = reduced ? 0.45 : 1 - pow(1-u, 3)
            g.setAlpha(1 - max(0, (u-0.55) / 0.45))
            g.setLineCap(.round)
            for i in 0..<10 {
                let theta = Double(i) * .pi / 5.0
                let r = 24 + expansion * (i % 2 == 0 ? 45 : 30)
                let d = r + (1 - u) * 10
                g.move(to: CGPoint(x: cos(theta)*r, y: sin(theta)*r))
                g.addLine(to: CGPoint(x: cos(theta)*d, y: sin(theta)*d))
                g.setLineWidth(5 * (1 - u) + 1)
                g.setStrokeColor([0x4bceda, 0xff9ac0, 0xffd56e, 0xffffff].map { rgb($0) }[i % 4].cgColor)
                g.strokePath()
            }
            let label = "+1" as NSString
            let style: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 27, weight: .bold),
                                                        .foregroundColor: NSColor.white]
            let size = label.size(withAttributes: style)
            let box = CGRect(x: -size.width/2-9, y: -size.height/2-3-12*expansion, width: size.width+18, height:size.height+6)
            rgb(0x14665d).withAlphaComponent(0.93).setFill()
            NSBezierPath(roundedRect: box, xRadius: 18, yRadius: 18).fill()
            label.draw(at: CGPoint(x: box.minX + 9, y: box.minY + 3), withAttributes: style)
            return
        }
        let age = max(0, t - born)
        let r = reduced ? 30.0 : 30 * min(1, 0.14 + age * 5) + 1.2 * sin(5*age)
        let rect = CGRect(x:-r, y:-r, width:r*2, height:r*2)
        g.setShadow(offset: .init(width: 0, height: -1), blur: 5, color: rgb(0x1b667f).withAlphaComponent(0.53).cgColor)
        g.setStrokeColor(NSColor.white.cgColor)
        g.setLineWidth(4.8)
        g.strokeEllipse(in: rect)
        g.setShadow(offset: .zero, blur: 0)
        g.saveGState()
        g.addEllipse(in: rect)
        g.clip()
        g.drawRadialGradient(Self.sheen, startCenter: CGPoint(x:-r*0.23, y:-r*0.23), startRadius: 0,
                             endCenter:.zero, endRadius:r, options:[.drawsAfterEndLocation])
        g.restoreGState()
        g.setLineCap(.round)
        for (start, end, color, width) in [(0.28,1.36,0xffadd7,3.5),(1.52,2.76,0x8be5fc,3.2),
                                             (3.60,4.53,0xffffff,4.9),(5.02,5.16,0xffffff,3.0)] {
            g.addArc(center:.zero, radius:r*0.78, startAngle:start, endAngle:end, clockwise:false)
            g.setStrokeColor(rgb(color).cgColor)
            g.setLineWidth(width)
            g.strokePath()
        }
    }
    private static let sheen = CGGradient(colorsSpace: CGColorSpace(name:CGColorSpace.sRGB)!,
        colors: [rgb(0xffffff).withAlphaComponent(0.34).cgColor, rgb(0x8cefff).withAlphaComponent(0.36).cgColor,
                 rgb(0xd2afff).withAlphaComponent(0.66).cgColor, rgb(0x47cadc).cgColor] as CFArray,
        locations:[0,0.57,0.88,1])!
}
