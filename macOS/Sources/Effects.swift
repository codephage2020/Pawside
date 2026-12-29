import AppKit

// Phase-locked to the pose. Pauses, frame skips and mirrored scenes use the
// same samples as the animation without keeping a particle queue for each panel.
enum Effects {
    private static func ramp(_ t: Double) -> Double {
        let u = min(1, max(0, t))
        return u*u*(3-2*u)
    }
    private static func envelope(_ t: Double) -> Double {
        ramp(t/0.19) * ramp((1-t)/0.53)
    }

    private static let dust = rgb(0xfff5d9)
    private static let sand = rgb(0xc39a6c)
    private static let gold = rgb(0xffcf44)
    private static let amber = rgb(0xcf721c)
    private static let coral = rgb(0xff677e)
    private static let berry = rgb(0xb73b58)

    // The white cutout and the colored edge keep the mark legible on both
    // dark and light desktops. Use the same pulse to fade both strokes.
    private static func mark(_ shape: NSBezierPath, _ paint: C, _ edge: C, _ alpha: Double) {
        fill(shape, .white.withAlphaComponent(alpha), .white.withAlphaComponent(alpha), 3.7)
        fill(shape, paint.withAlphaComponent(alpha), edge.withAlphaComponent(alpha), 1.25)
    }

    private static func streak(_ path: NSBezierPath, _ alpha: Double) {
        fill(path, nil, .white.withAlphaComponent(alpha), 4.3)
        fill(path, nil, sand.withAlphaComponent(alpha), 1.65)
    }

    static func behind(_ pet: Pet, _ p: Pose) {
        guard p.typing < 0.01, p.nap < 0.01 else { return }
        if p.flip > 0 && p.flip < 1 {
            let intensity = envelope(p.flip)
            for i in 0...1 {
                let r = i == 0 ? 51.0 : 58.0
                let end = 2 * Double.pi * p.flip + Double(i)*3
                let path = NSBezierPath()
                for n in 0...8 {
                    let a = end + Double(n)*(i == 0 ? 0.13 : 0.08)
                    let point = CGPoint(x:r*cos(a),y:-14-r*sin(a))
                    if n == 0 {path.move(to:point)} else {path.line(to:point)}
                }
                streak(path, 0.84*intensity)
            }
            return
        }
        let strength = ramp((p.run-0.28)/0.56)*p.walk
        guard strength > 0.01 else { return }
        let yaw = p.heading.isFinite ? p.heading : (p.right ? 0.78 : -0.78)
        let sx = sin(yaw), sy = cos(yaw)
        let cycle = p.stride/(2 * .pi)
        // Match the hind leg's transition from stance to flight.
        let lag = pet.dog ? 0.314 : 0.275
        let release = (pet.dog ? 0.608 : 0.635)-0.166*p.run
        let phase = pet == .fan ? cycle + 0.5-p.run*1.3/(2 * .pi) :
                    cycle + lag + (0.49-lag)*p.run - release
        for leg in 0...1 {
            let f = phase + Double(leg)*0.5
            let u = (f-floor(f))/0.65
            let alpha = strength*envelope(u)
            guard alpha > 0.01 else {continue}
            let span = 34 + 27*u
            let lateral = (leg == 0 ? 1.0 : -1.0)*(9+9*u)
            saved {
                translate(-span*sx + lateral*sy, 37-(8+15*u)*sy-8*u)
                let size = 0.5+0.6*ramp(u/0.63)
                scale(sx < 0 ? -size : size, size)
                let cloud = NSBezierPath()
                cloud.move(to:CGPoint(x:-5,y:4))
                cloud.curve(to:CGPoint(x:3,y:-2),controlPoint1:CGPoint(x:-15,y:1),controlPoint2:CGPoint(x:-4,y:-13))
                cloud.curve(to:CGPoint(x:7,y:4),controlPoint1:CGPoint(x:7,y:-4),controlPoint2:CGPoint(x:11,y:1))
                cloud.curve(to:CGPoint(x:-5,y:4),controlPoint1:CGPoint(x:4,y:6),controlPoint2:CGPoint(x:0,y:4))
                cloud.close()
                mark(cloud, dust, sand, alpha*0.78)
                fill(oval(-10,-5,4.4,4), .white.withAlphaComponent(alpha))
            }
        }
        let speed = strength*ramp((p.run-0.51)/0.4)
        guard speed > 0.02 else {return}
        saved {
            NSGraphicsContext.current!.cgContext.rotate(by:-yaw)
            for i in 0...1 {
                let f = cycle + Double(i)*0.5
                let u = f-floor(f)
                let x = i == 0 ? -21.0 : 17.0
                let y = -35-12*u
                let path = NSBezierPath()
                path.move(to:CGPoint(x:x,y:y))
                path.line(to:CGPoint(x:x,y:y-17+5*Double(i)))
                streak(path, speed*envelope(u)*0.77)
            }
        }
    }

    private static func star(_ x: Double, _ y: Double, _ size: Double, _ angle: Double, _ alpha: Double) {
        guard alpha > 0.01 else {return}
        saved {
            translate(x,y)
            NSGraphicsContext.current!.cgContext.rotate(by:angle)
            let d = size*0.35
            let a = NSBezierPath()
            a.move(to:CGPoint(x:0,y:-size))
            a.curve(to:CGPoint(x:size*0.82,y:0),controlPoint1:CGPoint(x:d,y:-d),controlPoint2:CGPoint(x:d,y:-d))
            a.curve(to:CGPoint(x:0,y:size),controlPoint1:CGPoint(x:d,y:d),controlPoint2:CGPoint(x:d,y:d))
            a.curve(to:CGPoint(x:-size*0.82,y:0),controlPoint1:CGPoint(x:-d,y:d),controlPoint2:CGPoint(x:-d,y:d))
            a.curve(to:CGPoint(x:0,y:-size),controlPoint1:CGPoint(x:-d,y:-d),controlPoint2:CGPoint(x:-d,y:-d))
            a.close()
            mark(a,gold,amber,alpha)
        }
    }

    static func above(_ pet: Pet, _ p: Pose, caughtAge: Double = 100) {
        guard p.typing < 0.01, p.nap < 0.01, p.flip == 0 || p.flip == 1 else {return}
        let yaw = p.heading.isFinite ? p.heading : (p.right ? 0.78 : -0.78)
        let dir = sin(yaw) >= 0 ? 1.0 : -1.0
        if caughtAge >= 0 && caughtAge < 0.76 {
            for i in -1...1 {
                let v = Double(i)
                let u = (caughtAge-0.052*(1+v))/0.65
                let alpha = envelope(u)
                let x = 18*dir+v*(12+21*u)
                let y = -34-13*(1-abs(v))-33*u+21*u*u
                star(x,y,(i == 0 ? 10 : 7)*sqrt(alpha),v*0.42+u*0.6,alpha)
            }
        } else if p.bat > 0.62 {
            let u = ramp((p.bat-0.62)/0.38)
            let x = dir*(pet.dog ? 56.0 : 49.0)
            let y = pet.dog ? 21.0 : 9.0
            star(x+dir*3*u,y-10-18*u,3+2.5*u,dir*0.34*u,u)
            star(x-dir*6*u,y+8+6*u,4+3*u,-dir*0.32,u)
        } else if p.call > 0.01 {
            saved {
                let u = p.call
                translate(36+3*sin(p.t*7), -45-10*u+2*cos(p.t*7))
                let s = 0.6+0.4*u+0.12*p.tap
                scale(s,s)
                NSGraphicsContext.current!.cgContext.rotate(by:0.19)
                let h = NSBezierPath()
                h.move(to:CGPoint(x:0,y:8))
                h.curve(to:CGPoint(x:0,y:-5),controlPoint1:CGPoint(x:-19,y:-4),controlPoint2:CGPoint(x:-6,y:-14))
                h.curve(to:CGPoint(x:0,y:8),controlPoint1:CGPoint(x:6,y:-14),controlPoint2:CGPoint(x:19,y:-4))
                h.close()
                mark(h,coral,berry,u)
                fill(oval(-4,-4,3.4,2.7),.white.withAlphaComponent(u*0.9))
            }
        }
    }
}
