import AppKit

// Draw in the same local coordinates as the portrait, including the preview
// panel. All motion is sampled from the interaction rather than a second timer.
enum PhotoPlay {
    private static let pastry = NSGradient(starting: rgb(0xffdc88), ending: rgb(0xe78132))!
    private static let rose = NSGradient(starting: rgb(0xff999d), ending: rgb(0xf34868))!
    private static let milk = NSGradient(starting: rgb(0xfffdf8), ending: rgb(0xffe9ce))!
    private static let toast = rgb(0x9b4c1b)

    private static func ease(_ v: Double) -> Double {
        let x = min(1, max(0, v))
        return x*x*(3-2*x)
    }

    private static func stamp(_ x: Double, _ y: Double, _ angle: Double, _ size: Double,
                              _ opacity: Double, _ draw: () -> Void) {
        guard opacity > 0.005, size > 0.005 else { return }
        saved {
            let g = NSGraphicsContext.current!.cgContext
            translate(x, y)
            g.rotate(by: angle)
            scale(size, size)
            if opacity == 1 {
                draw()
            } else {
                g.setAlpha(opacity)
                g.beginTransparencyLayer(auxiliaryInfo: nil)
                draw()
                g.endTransparencyLayer()
            }
        }
    }

    private static func glaze(_ path: NSBezierPath, _ gradient: NSGradient, _ edge: C) {
        fill(path, .white, .white, 3.6)
        gradient.draw(in: path, angle: 90)
        fill(path, nil, edge, 1.25)
    }

    private static func biscuit(_ dog: Bool) {
        let a = NSBezierPath()
        if dog {
            a.move(to: CGPoint(x: -8, y: -3.6))
            a.line(to: CGPoint(x: 8, y: -3.6))
            for _ in 0..<2 {
                a.curve(to: CGPoint(x: 13.5, y: 0), controlPoint1: CGPoint(x: 11, y: -11), controlPoint2: CGPoint(x: 20, y: -5))
                a.curve(to: CGPoint(x: 8, y: 3.6), controlPoint1: CGPoint(x: 20, y: 5), controlPoint2: CGPoint(x: 11, y: 11))
                a.line(to: CGPoint(x: -8, y: 3.6))
                a.transform(using: AffineTransform(scale: -1))
            }
            a.close()
            glaze(a, pastry, toast)
            for x in [-5.0, 0.0, 5.0] { fill(oval(x, 0, 1.9, 1.9), toast) }
            fill(oval(-12, -4, 3, 1.7), cream)
        } else {
            // A fish-shaped cookie with a scalloped tail and an embossed gill.
            a.move(to: CGPoint(x: -8, y: 0))
            a.curve(to: CGPoint(x: 8, y: -2.8), controlPoint1: CGPoint(x: -5, y: -8.2), controlPoint2: CGPoint(x: 2, y: -9))
            a.curve(to: CGPoint(x: 13.8, y: 0), controlPoint1: CGPoint(x: 16, y: -9), controlPoint2: CGPoint(x: 17, y: -7))
            a.curve(to: CGPoint(x: 8, y: 2.8), controlPoint1: CGPoint(x: 17, y: 7), controlPoint2: CGPoint(x: 16, y: 9))
            a.curve(to: CGPoint(x: -8, y: 0), controlPoint1: CGPoint(x: 2, y: 9), controlPoint2: CGPoint(x: -5, y: 8.2))
            a.close()
            glaze(a, pastry, toast)
            fill(oval(-3.4, -0.7, 2.7, 2.7), rgb(0x71350e))
            let gill = NSBezierPath()
            gill.move(to: CGPoint(x: 1, y: -3.6))
            gill.curve(to: CGPoint(x: 1, y: 3.6), controlPoint1: CGPoint(x: 3.5, y: -2), controlPoint2: CGPoint(x: 3.5, y: 2))
            fill(gill, nil, toast, 1.15)
        }
    }

    private static func glint(_ t: Double, _ x: Double, _ y: Double, _ radius: Double) {
        guard 0 < t && t < 1 else { return }
        let strength = sin(t * .pi)
        stamp(x, y - 5*t, t*0.48, radius*sqrt(strength)/5, strength) {
            let star = NSBezierPath()
            star.move(to: CGPoint(x: 5, y: 0))
            for _ in 0..<4 {
                star.curve(to: CGPoint(x: 0, y: 5), controlPoint1: CGPoint(x: 1.7, y: 0.6), controlPoint2: CGPoint(x: 0.6, y: 1.7))
                star.transform(using: AffineTransform(rotationByRadians: -.pi/2))
            }
            star.close()
            fill(star, .white, .white, 3)
            fill(star, rgb(0xffdf55), rgb(0xc7791b), 1.1)
        }
    }

    private static func heart(_ t: Double, _ x: Double, _ y: Double, _ size: Double, _ dir: Double) {
        guard 0 < t && t < 1 else { return }
        let lift = 1-(1-t)*(1-t)
        let pop = ease(t/0.22) + 0.13*sin(2 * .pi*t)
        stamp(x + dir*(9*t+3*sin(2 * .pi*t)), y - 23*lift, dir*(0.12 + 0.22*sin(.pi*t)),
              size*pop, ease(t/0.16)*ease((1-t)/0.29)) {
            let h = NSBezierPath()
            h.move(to: CGPoint(x: 0, y: 7.4))
            h.curve(to: CGPoint(x: 0, y: -4), controlPoint1: CGPoint(x: -16.8, y: -3), controlPoint2: CGPoint(x: -6, y: -11.8))
            h.curve(to: CGPoint(x: 0, y: 7.4), controlPoint1: CGPoint(x: 6, y: -11.8), controlPoint2: CGPoint(x: 16.8, y: -3))
            h.close()
            glaze(h, rose, rgb(0xbe3753))
            fill(oval(-4, -3.7, 3.6, 2.4), .white)
        }
    }

    private static func feed(_ pet: Pet, _ u: Double) {
        let dir = pet == .liu ? -1.0 : 1.0
        let x = pet.dog ? 7.5 : pet == .liu ? -1.7 : 5.0
        let y = pet.dog ? -33.0 : -30.5
        // Arc toward the muzzle. Hold for the open-mouth pose, then bite.
        if u < 0.47 {
            let a = ease((u-0.17)/0.23)
            let bite = ease((u-0.4)/0.07)
            let tx = x + dir*(28*(1-a*a) + 3*(1-bite))
            let ty = 8 + (y-8)*a - 34*a*(1-a)
            let size = ease(u/0.08)*(1-bite)*(1-0.21*a)*(1+0.1*sin(2 * .pi*min(1, u/0.24)))
            stamp(tx, ty, dir*(-0.4 + a*0.53), size, ease(u/0.06)) {
                scale(dir, 1)
                biscuit(pet.dog)
            }
            glint((u-0.04)/0.16, dir*46, -4, 4)
        }
        // The pieces travel along separate parabolas and fall away before
        // the lick ends. Sampled offsets are stable even when frames drop.
        for (i, velocity) in [-25.0, 17.0, 26.0, -14.0].enumerated() {
            let t = (u-0.42-0.014*Double(i))/0.225
            guard 0 < t && t < 1 else { continue }
            let rise = i.isMultiple(of: 2) ? 8.0 : -13.0
            let r = i.isMultiple(of: 2) ? 3.7 : 2.8
            stamp(x+velocity*t, y+4+41*t*t-rise*t, velocity*t*0.2, 1, ease((1-t)*2)) {
                fill(oval(0, 0, r, r*0.82), rgb(0xffbc5f), toast, 0.8)
            }
        }
        heart((u-0.56)/0.43, dir*20, -48, 1.04, dir)
        glint((u-0.68)/0.2, dir*13, -60, 4.5)
    }

    private static func scritch(_ pet: Pet, _ u: Double) {
        let dir = pet == .liu ? -1.0 : 1.0
        let x = pet.dog ? 6.0 : pet == .liu ? -10.0 : 8.0
        let y = pet.dog ? -48.0 : -50.0
        // Two strokes with the paw lifting slightly between passes.
        let t = min(1, max(0, (u-0.095)/0.75))
        let a = cos(2 * .pi*t)
        let push = 1-a*a
        let show = ease(u/0.14)*ease((0.96-u)/0.15)
        stamp(x-dir*14*a, y-11+9*push-8*(1-show), -dir*0.39*a, show*(1-0.12*push), show) {
            let pad = NSBezierPath()
            pad.appendOval(in: NSRect(x: -8.8, y: -2.8, width: 17.6, height: 13.2))
            for i in -1...1 {
                let b = Double(i)
                pad.appendOval(in: NSRect(x: b*7-4, y: -11+3*abs(b), width: 8, height: 9))
            }
            fill(pad, nil, rgb(0x8d604c), 2.3)
            milk.draw(in: pad, angle: 90)
            for i in -1...1 {
                let b = Double(i)
                fill(oval(7*b, -6.7+3*abs(b), 4.5, 5.1), rgb(0xffab9b))
            }
            rose.draw(in: oval(0, 4, 11.2, 8), angle: 90)
        }
        for k in 0..<2 {
            let side = k == 0 ? dir : -dir
            let age = u-Double(k)*0.375
            for j in 0..<3 {
                let f = Double(j)
                glint((age-0.157-0.059*f)/0.23, x+side*(f-1)*10, y-2+2*f, 4.5-0.8*f)
            }
            heart((age-0.214)/0.408, x-side*17, y+1, k == 0 ? 0.88:1.08, -side)
        }
    }

    static func draw(_ pet: Pet, _ p: Pose) {
        guard p.photoPhase > 0 && p.photoPhase < 1 else { return }
        switch PhotoActivity(rawValue: p.photoAction) {
        case .snack: feed(pet, p.photoPhase)
        case .petting: scritch(pet, p.photoPhase)
        default: break
        }
    }
}
