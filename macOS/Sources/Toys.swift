import AppKit

enum ToyKind { case ball, feather }

func drawToy(_ kind: ToyKind, clock: Double, angle: Double, lift: Double, alpha: Double, scaleFactor: Double=1, shadow: Double=1) {
    guard alpha > 0, let g = NSGraphicsContext.current?.cgContext else { return }
    g.saveGState()
    // Fade as a group so the sticker rim never shows through the toy.
    if alpha < 1 {
        g.setAlpha(alpha)
        g.beginTransparencyLayer(in: CGRect(x: -104, y: -lift-120, width: 208, height: 232+lift), auxiliaryInfo: nil)
    }
    let height = max(0, min(1, lift/72))
    g.saveGState()
    g.translateBy(x: kind == .ball ? 0 : -21*cos(angle), y: 0)
    g.setAlpha(shadow*(1-height*0.67))
    g.scaleBy(x: (kind == .ball ? 23 : 19+24*abs(cos(angle))) + height*6, y: 6+height*3)
    g.drawRadialGradient(ToyArt.shadow, startCenter: .zero, startRadius: 0,
                         endCenter: .zero, endRadius: 1, options: [])
    g.restoreGState()
    g.translateBy(x: 0, y: -16-lift)
    g.scaleBy(x:scaleFactor,y:scaleFactor)
    g.setLineCap(.round)
    g.setLineJoin(.round)
    switch kind {
    case .ball: ToyArt.ball(g, angle)
    case .feather: ToyArt.feather(g, angle, clock)
    }
    if alpha < 1 { g.endTransparencyLayer() }
    g.restoreGState()
}

private enum ToyArt {
    typealias P = CGPoint
    static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    static func gradient(_ colors: NSColor...) -> CGGradient {
        CGGradient(colorsSpace: space, colors: colors.map { $0.cgColor } as CFArray, locations: nil)!
    }
    static let shadow = gradient(rgb(0x3d2c1f).withAlphaComponent(0.25),
                                 rgb(0x3d2c1f).withAlphaComponent(0.10),
                                 rgb(0x3d2c1f).withAlphaComponent(0))
    static let rubber = gradient(rgb(0xffab6a), rgb(0xff5a40), rgb(0xf33637), rgb(0xbc2343))
    static let band = gradient(rgb(0xfffbee), rgb(0xffefbe), rgb(0xf5b378))
    static let gold = gradient(rgb(0xffffc4), rgb(0xffdc53), rgb(0xffac1a), rgb(0xca5916))
    static let turquoise = gradient(rgb(0xc8fff7), rgb(0x39dace), rgb(0x008898))
    static let coral = gradient(rgb(0xffd2bd), rgb(0xff7786), rgb(0xcf2c68))
    static let lilac = gradient(rgb(0xe7caff), rgb(0xb28cf7), rgb(0x7059cc))

    static func stroke(_ g: CGContext, _ path: CGPath, _ color: NSColor, _ width: Double) {
        g.addPath(path)
        g.setStrokeColor(color.cgColor)
        g.setLineWidth(width)
        g.strokePath()
    }
    static func sphere(_ g: CGContext, _ r: Double, _ paint: CGGradient) {
        let circle = CGRect(x: -r, y: -r, width: 2*r, height: 2*r)
        g.setFillColor(NSColor.white.cgColor)
        g.fillEllipse(in: circle.insetBy(dx: -2, dy: -2))
        g.saveGState()
        g.addEllipse(in: circle)
        g.clip()
        let light = P(x: -r*0.38, y: -r*0.48)
        g.drawRadialGradient(paint, startCenter: light, startRadius: 0, endCenter: light,
                             endRadius: r*1.56, options: .drawsAfterEndLocation)
        g.restoreGState()
    }
    static func glint(_ g: CGContext, _ size: Double) {
        g.saveGState()
        g.translateBy(x: -size*0.42, y: -size*0.51)
        g.rotate(by: -0.63)
        g.setFillColor(NSColor.white.withAlphaComponent(0.92).cgColor)
        g.fillEllipse(in: CGRect(x: -size*0.23, y: -size*0.14, width: size*0.46, height: size*0.28))
        g.restoreGState()
    }
    static func ball(_ g: CGContext, _ angle: Double) {
        sphere(g, 15, rubber)
        g.saveGState()
        g.addEllipse(in: CGRect(x: -15, y: -15, width: 30, height: 30))
        g.clip()
        // Spin the print while keeping the light fixed in screen space.
        let stripe = CGMutablePath()
        stripe.move(to: P(x: -18, y: 5))
        stripe.addCurve(to: P(x: 15, y: -11), control1: P(x: -6, y: 9), control2: P(x: 10, y: -2))
        stripe.addLine(to: P(x: 17, y: -6))
        stripe.addCurve(to: P(x: -14, y: 10), control1: P(x: 12, y: 5), control2: P(x: -4, y: 15))
        stripe.closeSubpath()
        stripe.addEllipse(in: CGRect(x: 5.5, y: 7.1, width: 3.5, height: 3.5))
        var spin = CGAffineTransform(rotationAngle: angle)
        g.addPath(stripe.copy(using: &spin)!)
        g.clip()
        g.drawRadialGradient(band, startCenter: P(x: -6, y: -8), startRadius: 0,
                             endCenter: P(x: -6, y: -8), endRadius: 24, options: .drawsAfterEndLocation)
        g.restoreGState()
        glint(g, 15)
    }
    static func feather(_ g: CGContext, _ angle: Double, _ t: Double) {
        g.saveGState()
        g.rotate(by: angle)
        let wave = 6.5*t
        let sway = sin(wave)
        // Loose ends lag the binding. The two streamers have different lengths.
        for side in [-1.0, 1.0] {
            let ribbon = CGMutablePath()
            let bend = sin(wave-1.4+side*0.7)
            ribbon.move(to: P(x: -6, y: 0))
            ribbon.addCurve(to: P(x: -51, y: 7*side+6*sway),
                            control1: P(x: -25, y: 3*sway), control2: P(x: -32, y: -5*side))
            ribbon.addCurve(to: P(x: -79-6*side, y: 7*side+11*bend),
                            control1: P(x: -65, y: 17*side+7*sway), control2: P(x: -70, y: 10*bend))
            stroke(g, ribbon, .white, 7)
            stroke(g, ribbon, rgb(side > 0 ? 0xff5880 : 0x41c8ef), 3.9)
        }
        func plume(_ length: Double, _ width: Double, _ tilt: Double, _ paint: CGGradient, rim: Bool) {
            g.saveGState()
            g.translateBy(x: -7, y: 0)
            g.rotate(by: tilt)
            g.scaleBy(x: length/50, y: width/18)
            let shape = CGMutablePath()
            shape.move(to: .zero)
            shape.addCurve(to: P(x: -25,y: -10), control1: P(x: -12,y: -1), control2: P(x: -11,y: -9))
            shape.addLine(to: P(x: -22,y: -6))
            shape.addCurve(to: P(x: -50,y: -3), control1: P(x: -31,y: -14), control2: P(x: -43,y: -11))
            shape.addCurve(to: P(x: -31,y: 6), control1: P(x: -43,y: -2), control2: P(x: -41,y: 4))
            shape.addLine(to: P(x: -29,y: 3))
            shape.addLine(to: P(x: -28,y: 7))
            shape.addCurve(to: .zero, control1: P(x: -13,y: 9), control2: P(x: -12,y: 3))
            shape.closeSubpath()
            if rim {
                stroke(g, shape, .white, 3.6)
                g.restoreGState()
                return
            }
            g.addPath(shape)
            g.clip()
            g.drawLinearGradient(paint, start: P(x: -31,y: -11), end: P(x: -24,y: 8),
                                 options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            let shaft = CGMutablePath()
            shaft.move(to: .zero)
            shaft.addQuadCurve(to: P(x: -41,y: -4), control: P(x: -23,y: 2))
            stroke(g, shaft, .white.withAlphaComponent(0.62), 1.5)
            g.restoreGState()
        }
        for rim in [true, false] {
            plume(45, 16, -0.39+0.11*sway, lilac, rim: rim)
            plume(53, 18, 0.34+0.11*sin(wave+1.2), coral, rim: rim)
            plume(59, 19, -0.06+0.10*sin(wave+0.4), turquoise, rim: rim)
        }
        g.restoreGState()
        sphere(g, 9.6, gold)
        g.saveGState()
        g.rotate(by: 0.29*sin(t*10))
        let seam = CGMutablePath()
        seam.move(to: P(x: -9, y: 0))
        seam.addQuadCurve(to: P(x: 9,y: 0), control: P(x: 0,y: 3.5))
        stroke(g, seam, rgb(0xd97a16), 1.4)
        g.setFillColor(rgb(0x6b361f).cgColor)
        g.fillEllipse(in: CGRect(x: -2.25, y: 3, width: 4.5, height: 4.5))
        g.fill(CGRect(x: -0.85, y: 6, width: 1.7, height: 3.5))
        g.restoreGState()
        glint(g, 9.6)
    }
}
