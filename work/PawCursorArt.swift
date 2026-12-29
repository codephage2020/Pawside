import AppKit

// The same role names drive the Mac cursor registry and the Windows exporter.
// Geometry is in points from the upper left. Scale changes only the bitmap.
enum PawCursorRole: String, CaseIterable, Hashable {
    case arrow, iBeam, busy, crosshair, upArrow, resizeNWSE, resizeNESW, resizeEW, resizeNS, move
    case notAllowed, pointingHand, appStarting, help, pin, person, pen
    case openHand, closedHand, iBeamVertical, cell, copy, alias, context, zoomIn, zoomOut
    case resizeN, resizeNE, resizeE, resizeSE, resizeS, resizeSW, resizeW, resizeNW
    case column, row, resizeLeft, resizeRight, resizeUp, resizeDown
    case poof, countUp, countDown, countBoth, captureArea, captureAreaClip, captureWindow, captureWindowClip
}

enum PawCursorArt {
    private static func canvas(_ edge: Int) -> CGContext? {
        CGContext(data: nil, width: edge, height: edge, bitsPerComponent: 8, bytesPerRow: edge * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    static func render(_ role: PawCursorRole, paw: CGImage, scale: Int, frame: Int = 0)
        -> (image: CGImage, size: CGSize, hotSpot: CGPoint)? {
        guard (1...16).contains(scale) else { return nil }
        let side = role == .arrow ? 26 : 32
        let edge = side * scale
        guard let g = canvas(edge) else { return nil }
        g.translateBy(x: 0, y: CGFloat(edge))
        g.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
        g.interpolationQuality = .high
        g.setLineCap(.round)
        g.setLineJoin(.round)
        let painter = Artist(g: g, paw: paw)
        guard let hot = painter.paint(role, frame: frame), let image = g.makeImage() else { return nil }
        return (image, CGSize(width: side, height: side), hot)
    }

    private struct Artist {
        let g: CGContext
        let paw: CGImage
        let white = CGColor(gray: 1, alpha: 1)
        let ink = CGColor(red: 0.16, green: 0.10, blue: 0.10, alpha: 1)
        let tip = CGPoint(x: 1, y: 1)
        let center = CGPoint(x: 16, y: 16)

        func color(_ rgb: Int) -> CGColor {
            CGColor(red: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
                    blue: CGFloat(rgb & 255) / 255, alpha: 1)
        }

        func at(_ x: CGFloat, _ y: CGFloat, angle: CGFloat = 0, draw: () -> Void) {
            g.saveGState()
            g.translateBy(x: x, y: y)
            g.rotate(by: angle * .pi / 180)
            draw()
            g.restoreGState()
        }

        func stamp(_ image: CGImage) {
            at(16, 16) {
                g.scaleBy(x: 1, y: -1)
                g.draw(image, in: CGRect(x: -16, y: -16, width: 32, height: 32))
            }
        }

        func printPaw(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat? = nil, angle: CGFloat = 0) {
            let height = h ?? w
            // Rasterize rotated poses once at the largest native scale.
            // Core Graphics can otherwise alias their outlines at small sizes.
            if angle != 0, let hi = PawCursorArt.canvas(320) {
                hi.translateBy(x: x * 10, y: (32 - y) * 10)
                hi.rotate(by: -angle * .pi / 180)
                hi.interpolationQuality = .high
                hi.draw(paw, in: CGRect(x: -w * 5, y: -height * 5, width: w * 10, height: height * 10))
                if let image = hi.makeImage() { stamp(image); return }
            }
            at(x, y, angle: angle) {
                g.scaleBy(x: 1, y: -1)
                g.draw(paw, in: CGRect(x: -w / 2, y: -height / 2, width: w, height: height))
            }
        }

        // Separate halo and ink passes keep line weight consistent at every scale.
        func stroke(_ path: CGPath, _ width: CGFloat, _ paint: CGColor) {
            g.setLineWidth(width)
            g.setStrokeColor(paint)
            g.addPath(path)
            g.strokePath()
        }

        func outline(_ path: CGPath, _ width: CGFloat = 2, fill: CGColor? = nil) {
            stroke(path, width + 2.4, white)
            if let fill {
                g.setFillColor(fill)
                g.addPath(path)
                g.fillPath()
            }
            stroke(path, width, ink)
        }

        func line(_ segments: [[CGPoint]], _ width: CGFloat = 2) {
            let p = CGMutablePath()
            for points in segments { p.addLines(between: points) }
            outline(p, width)
        }

        func dot(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ paint: CGColor) {
            g.setFillColor(paint)
            g.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius))
        }

        // Extend the leading toe from the pet's actual artwork. Sampling
        // before reducing to display size preserves the outline at 1x.
        func pointingPaw() -> CGPoint? {
            guard let source = PawCursorArt.canvas(128), let pose = PawCursorArt.canvas(192),
                  let src = source.data?.assumingMemoryBound(to: UInt8.self),
                  let dst = pose.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
            defer { withExtendedLifetime(source) {} }
            source.draw(paw, in: CGRect(x: 0, y: 0, width: 128, height: 128))
            let c = cos(0.20), s = sin(0.20)
            var tip: CGPoint?
            for j in 0..<192 {
                let y = (Double(j) + 0.5) / 6
                let t = min(1, max(0, (20 - y) / 15.5))
                let reach = 6.6 * t * t * (3 - 2 * t)
                var first = 192, last = 0
                for i in 0..<192 {
                    let x = (Double(i) + 0.5) / 6
                    let u = x - 16.5
                    let v = y - 19.5 + reach * min(1, max(0, (6.2 - abs(x - 10.4)) / 2.9))
                    let px = (c * u + s * v) * (128.0 / 25.0) + 63.5
                    let py = (c * v - s * u) * (128.0 / 23.0) + 63.5
                    guard px >= 0, py >= 0, px < 127, py < 127 else { continue }
                    let dx = px - Double(Int(px)), dy = py - Double(Int(py))
                    let offset = (128 * Int(py) + Int(px)) * 4, index = (192 * j + i) * 4
                    for channel in 0..<4 {
                        let k = offset + channel
                        let top = Double(src[k]) * (1 - dx) + Double(src[k + 4]) * dx
                        let low = Double(src[k + 512]) * (1 - dx) + Double(src[k + 516]) * dx
                        dst[index + channel] = UInt8(top * (1 - dy) + low * dy + 0.5)
                    }
                    if tip == nil, dst[index + 3] > 224 {
                        first = min(first, i)
                        last = i
                    }
                }
                // Bind to the first solid fingertip, even with a different
                // silhouette. Use the same whole-point hotspot at every scale.
                if tip == nil, last - first >= 9 {
                    tip = CGPoint(x: round(Double(first + last + 1) / 12), y: ceil(y))
                }
            }
            guard let image = pose.makeImage() else { return nil }
            stamp(image)
            return tip
        }

        func arrow(_ size: CGFloat = 23) {
            printPaw(3 + size / 2, 3 + size / 2, size)
            let p = CGMutablePath()
            p.addLines(between: [tip, CGPoint(x: 8.2, y: 4.3),
                                 CGPoint(x: 4.4, y: 4.9), CGPoint(x: 2.3, y: 8.2)])
            p.closeSubpath()
            stroke(p, 2, white)
            g.setFillColor(CGColor(red: 0.12, green: 0.09, blue: 0.095, alpha: 1))
            g.addPath(p)
            g.fillPath()
        }

        func paint(_ role: PawCursorRole, frame: Int) -> CGPoint? {
            switch role {
            case .arrow:
                arrow()
                return tip
            case .pointingHand:
                return pointingPaw()
            case .openHand:
                printPaw(16, 16, 28, angle: 23)
                return center
            case .closedHand:
                printPaw(16, 17, 23, 18, angle: 26)
                line([[CGPoint(x: 2.3, y: 10.5), CGPoint(x: 5.3, y: 13.5), CGPoint(x: 2.3, y: 16.5)],
                      [CGPoint(x: 29.7, y: 10.5), CGPoint(x: 26.7, y: 13.5), CGPoint(x: 29.7, y: 16.5)]], 1.8)
                return center
            case .iBeam, .iBeamVertical:
                let vertical = role == .iBeamVertical
                let hot = vertical ? CGPoint(x: 16, y: 18) : CGPoint(x: 13, y: 16)
                at(hot.x, hot.y, angle: vertical ? 90 : 0) {
                    let p = CGMutablePath()
                    p.move(to: CGPoint(x: 0, y: -8))
                    p.addLine(to: CGPoint(x: 0, y: 8))
                    for i: CGFloat in [-1, 1] {
                        p.move(to: CGPoint(x: -4, y: i * 10))
                        p.addQuadCurve(to: CGPoint(x: 0, y: i * 8), control: CGPoint(x: 0, y: i * 10))
                        p.addQuadCurve(to: CGPoint(x: 4, y: i * 10), control: CGPoint(x: 0, y: i * 10))
                    }
                    outline(p, 1.85)
                }
                printPaw(vertical ? 25 : 21, vertical ? 9 : 6, 11)
                return hot
            case .crosshair, .cell:
                let cell = role == .cell
                let p = CGMutablePath()
                for direction in 0..<4 {
                    var t = CGAffineTransform(translationX: 16, y: 16)
                    t = t.rotated(by: CGFloat(direction) * .pi / 2)
                    p.move(to: CGPoint(x: cell ? 0 : 3, y: 0).applying(t))
                    p.addLine(to: CGPoint(x: cell ? 11 : 13, y: 0).applying(t))
                }
                outline(p, cell ? 5 : 1.8)
                if cell { stroke(p, 2, white) } else { dot(16, 16, 1.48, white); dot(16, 16, 0.75, ink) }
                printPaw(25, 7, 12)
                return center
            case .busy:
                spinner(16, 16, large: true, frame: frame)
                return center
            case .notAllowed:
                printPaw(16, 16, 22)
                let ring = CGMutablePath()
                ring.addEllipse(in: CGRect(x: 4, y: 4, width: 24, height: 24))
                ring.move(to: CGPoint(x: 7.5, y: 7.5))
                ring.addLine(to: CGPoint(x: 24.5, y: 24.5))
                outline(ring, 5)
                stroke(ring, 2.5, color(0xff6760))
                return center
            case .copy, .alias, .context, .help, .appStarting, .pin, .person:
                arrow(21)
                badge(role, frame: frame)
                return tip
            case .zoomIn, .zoomOut:
                line([[CGPoint(x: 20.6, y: 20.6), CGPoint(x: 25, y: 25)]], 4)
                printPaw(24.5, 24.5, 15)
                let lens = CGPath(ellipseIn: CGRect(x: 3, y: 3, width: 18, height: 18), transform: nil)
                outline(lens, 2.4)
                var marks = [[CGPoint(x: 8, y: 12), CGPoint(x: 16, y: 12)]]
                if role == .zoomIn { marks.append([CGPoint(x: 12, y: 8), CGPoint(x: 12, y: 16)]) }
                line(marks)
                return CGPoint(x: 12, y: 12)
            case .poof:
                arrow(19)
                let puff = CGMutablePath()
                puff.move(to: CGPoint(x: 18, y: 28))
                puff.addCurve(to: CGPoint(x: 16, y: 20), control1: CGPoint(x: 11, y: 30), control2: CGPoint(x: 10, y: 21))
                puff.addCurve(to: CGPoint(x: 25, y: 19), control1: CGPoint(x: 13, y: 12), control2: CGPoint(x: 24, y: 11))
                puff.addCurve(to: CGPoint(x: 26, y: 27), control1: CGPoint(x: 31, y: 17), control2: CGPoint(x: 32, y: 27))
                puff.addCurve(to: CGPoint(x: 18, y: 28), control1: CGPoint(x: 26, y: 31), control2: CGPoint(x: 19, y: 31))
                outline(puff, 1.8, fill: white)
                line([[CGPoint(x: 26, y: 12), CGPoint(x: 28, y: 10)],
                      [CGPoint(x: 9, y: 26), CGPoint(x: 6, y: 27)]], 1.6)
                return tip
            case .countUp, .countDown, .countBoth:
                count(role, frame)
                return center
            case .captureArea, .captureAreaClip:
                let p = CGMutablePath()
                p.addEllipse(in: CGRect(x: 10, y: 10, width: 12, height: 12))
                p.addLines(between: [CGPoint(x: 2.5, y: 16), CGPoint(x: 29.5, y: 16)])
                p.addLines(between: [CGPoint(x: 16, y: 2.5), CGPoint(x: 16, y: 29.5)])
                outline(p, 1.6)
                printPaw(25, 7, 12)
                if role == .captureAreaClip { clipboard() }
                return center
            case .captureWindow, .captureWindowClip:
                let camera = CGPath(roundedRect: CGRect(x: 3, y: 7.5, width: 26, height: 18),
                                    cornerWidth: 3, cornerHeight: 3, transform: nil)
                line([[CGPoint(x: 8, y: 6), CGPoint(x: 12, y: 6)]], 4)
                outline(camera, 2, fill: color(0x9ad6ff))
                dot(24.8, 11.5, 1.5, ink)
                dot(16, 16, 7.4, ink)
                printPaw(16, 16, 14)
                if role == .captureWindowClip { clipboard() }
                return center
            case .pen:
                let pen = CGMutablePath()
                pen.addLines(between: [CGPoint(x: 2, y: 29), CGPoint(x: 4, y: 22), CGPoint(x: 21, y: 5),
                                       CGPoint(x: 26, y: 10), CGPoint(x: 9, y: 27)])
                pen.closeSubpath()
                outline(pen, 1.6, fill: color(0xffcf74))
                line([[CGPoint(x: 5, y: 22), CGPoint(x: 9, y: 26)]], 1.6)
                printPaw(23, 8.5, 17, angle: 58)
                return CGPoint(x: 2, y: 29)
            case .upArrow:
                line([[CGPoint(x: 16, y: 3), CGPoint(x: 16, y: 18)],
                      [CGPoint(x: 8, y: 11), CGPoint(x: 16, y: 3), CGPoint(x: 24, y: 11)]], 3)
                printPaw(16, 21.5, 19, angle: 22)
                return CGPoint(x: 16, y: 3)
            case .resizeN, .resizeNE, .resizeE, .resizeSE, .resizeS, .resizeSW, .resizeW, .resizeNW,
                 .resizeNS, .resizeEW, .resizeNWSE, .resizeNESW, .move, .row, .column,
                 .resizeLeft, .resizeRight, .resizeUp, .resizeDown:
                resize(role)
                return center
            }
        }

        // The clipboard mark distinguishes capture-to-clipboard from save-to-file.
        func clipboard() {
            let board = CGPath(roundedRect: CGRect(x: 19, y: 17, width: 10.5, height: 13), cornerWidth: 1.8,
                               cornerHeight: 1.8, transform: nil)
            outline(board, 1.6, fill: color(0xffdb8d))
            let clip = CGPath(roundedRect: CGRect(x: 22, y: 15.5, width: 4.5, height: 3.5),
                              cornerWidth: 1, cornerHeight: 1, transform: nil)
            g.setFillColor(white)
            g.addPath(clip)
            g.fillPath()
            stroke(clip, 1.4, ink)
            let rules = CGMutablePath()
            for y: CGFloat in [22.5, 25.5] {
                rules.addLines(between: [CGPoint(x: 22, y: y), CGPoint(x: 26.5, y: y)])
            }
            stroke(rules, 1.2, ink)
        }

        func count(_ role: PawCursorRole, _ frame: Int) {
            let tick = max(0, frame) % (role == .countBoth ? 10 : 6)
            let down = role == .countDown || (role == .countBoth && tick >= 5)
            let value = down ? (role == .countBoth ? 10 : 5) - tick : tick
            printPaw(14, 16, 24, angle: 20)
            at(24, 7.5, angle: down ? 180 : 0) {
                if role == .countBoth {
                    line([[CGPoint(x: -3, y: -1.5), .init(x: 0, y: -4.5), .init(x: 3, y: -1.5)],
                          [CGPoint(x: -2, y: 1.5), .init(x: 0, y: 3.5), .init(x: 2, y: 1.5)]], 1.85)
                } else {
                    line([[CGPoint(x: -3, y: 0), .init(x: 0, y: -3), .init(x: 3, y: 0)],
                          [CGPoint(x: 0, y: -2), .init(x: 0, y: 4)]], 2.1)
                }
            }
            let badge = CGPath(ellipseIn: CGRect(x: 16, y: 16, width: 14, height: 14), transform: nil)
            outline(badge, 1.65, fill: color(0xffdc98))
            let glyphs = [[0,1,3,5,4,2,0], [0,1,3,5], [0,1,3,2,4,5], [0,1,3,2,3,5,4], [0,2,3,1,3,5], [1,0,2,3,5,4]]
            let path = CGMutablePath()
            path.addLines(between: glyphs[value].map { CGPoint(x: 21 + 4 * ($0 % 2), y: 19 + 4 * ($0 / 2)) })
            stroke(path, 1.85, ink)
        }

        func spinner(_ x: CGFloat, _ y: CGFloat, large: Bool, frame: Int) {
            let radius: CGFloat = large ? 12.5 : 5.1
            let weight: CGFloat = large ? 2.0 : 1.45
            if large {
                printPaw(x, y, 18)
            } else {
                dot(x, y, 8.6, white)
                dot(x, y, 7.5, ink)
            }
            at(x, y) {
                for index in 0..<8 {
                    let direction = CGFloat(index) * .pi / 4
                    let dx = cos(direction) * radius, dy = sin(direction) * radius
                    if large { dot(dx, dy, weight + 1.1, white); dot(dx, dy, weight + 0.55, ink) }
                    let bright = CGFloat((index - (frame & 7) - 1) & 7) / 7
                    dot(dx, dy, weight, CGColor(red: 0.1 + bright * 0.6, green: 0.21 + bright * 0.74,
                                                 blue: 0.51 + bright * 0.49, alpha: 1))
                }
            }
        }

        func badge(_ role: PawCursorRole, frame: Int) {
            if role == .appStarting {
                spinner(22.5, 22.5, large: false, frame: frame)
                return
            }
            let ring = CGPath(ellipseIn: CGRect(x: 15, y: 15, width: 15, height: 15), transform: nil)
            let p = CGMutablePath()
            var weight: CGFloat = 2
            var badge = ring
            var paint = color(0x9ee8b2)
            switch role {
            case .copy:
                p.addLines(between: [CGPoint(x: 18.5, y: 22.5), CGPoint(x: 26.5, y: 22.5)])
                p.addLines(between: [CGPoint(x: 22.5, y: 18.5), CGPoint(x: 22.5, y: 26.5)])
            case .alias:
                paint = color(0xd1bdff)
                p.move(to: CGPoint(x: 26, y: 25.8))
                p.addQuadCurve(to: CGPoint(x: 19, y: 21), control: CGPoint(x: 26, y: 21))
                p.addLines(between: [CGPoint(x: 22, y: 18.6), CGPoint(x: 19, y: 21), CGPoint(x: 22, y: 24)])
            case .help:
                paint = color(0x9ad6ff)
                p.move(to: CGPoint(x: 19.7, y: 20.7))
                p.addCurve(to: CGPoint(x: 25.3, y: 20.5), control1: CGPoint(x: 19.7, y: 17.5),
                           control2: CGPoint(x: 25.3, y: 17.5))
                p.addCurve(to: CGPoint(x: 22.5, y: 24), control1: CGPoint(x: 25.3, y: 22.5),
                           control2: CGPoint(x: 22.5, y: 22.5))
                p.addLines(between: [CGPoint(x: 22.5, y: 26.6), CGPoint(x: 22.5, y: 26.7)])
            case .context:
                paint = color(0xffebca)
                badge = CGPath(roundedRect: CGRect(x: 14.5, y: 16, width: 15.5, height: 13),
                               cornerWidth: 3, cornerHeight: 3, transform: nil)
                weight = 1.5
                for y: CGFloat in [19.5, 22.5, 25.5] {
                    p.addLines(between: [CGPoint(x: 18, y: y), CGPoint(x: 26.5, y: y)])
                }
            case .pin:
                paint = color(0xffb3b2)
                p.move(to: CGPoint(x: 22.5, y: 26.8))
                p.addCurve(to: CGPoint(x: 22.5, y: 18.3), control1: CGPoint(x: 18, y: 22), control2: CGPoint(x: 18, y: 18.3))
                p.addCurve(to: CGPoint(x: 22.5, y: 26.8), control1: CGPoint(x: 27, y: 18.3), control2: CGPoint(x: 27, y: 22))
                p.closeSubpath()
            case .person:
                paint = color(0x9de3eb)
                p.move(to: CGPoint(x: 18.6, y: 25.7))
                p.addQuadCurve(to: CGPoint(x: 26.4, y: 25.7), control: CGPoint(x: 22.5, y: 20.7))
            default: return
            }
            outline(badge, 1.6, fill: paint)
            stroke(p, weight, ink)
            if role == .pin { dot(22.5, 21.3, 1, ink) }
            if role == .person { dot(22.5, 20, 2.3, ink) }
        }

        func resize(_ role: PawCursorRole) {
            let angle: CGFloat
            switch role {
            case .resizeE, .resizeEW, .move, .column, .resizeRight: angle = 0
            case .resizeSE, .resizeNWSE: angle = 45
            case .resizeS, .resizeNS, .row, .resizeDown: angle = 90
            case .resizeSW: angle = 135
            case .resizeW, .resizeLeft: angle = 180
            case .resizeNW: angle = 225
            case .resizeN, .resizeUp: angle = 270
            case .resizeNE, .resizeNESW: angle = 315
            default: return
            }
            let division = [.column, .row, .resizeLeft, .resizeRight, .resizeUp, .resizeDown].contains(role)
            let two = [.resizeEW, .resizeNS, .resizeNWSE, .resizeNESW, .move, .column, .row].contains(role)
            let extent: CGFloat = [45, 135, 225, 315].contains(angle) ? 15 : 13
            at(16, 16, angle: angle) {
                let p = CGMutablePath()
                func add(_ angle: CGFloat) {
                    let t = CGAffineTransform(rotationAngle: angle)
                    p.addLines(between: [CGPoint(x: 0, y: 0), CGPoint(x: extent, y: 0)].map { $0.applying(t) })
                    p.addLines(between: [CGPoint(x: extent - 4, y: -4), CGPoint(x: extent, y: 0),
                                         CGPoint(x: extent - 4, y: 4)].map { $0.applying(t) })
                }
                add(0)
                if two { add(.pi) }
                if role == .move { add(.pi / 2); add(-.pi / 2) }
                if division {
                    p.addLines(between: [CGPoint(x: 0, y: -11), CGPoint(x: 0, y: 11)])
                }
                outline(p, 2.6)
            }
            let position: CGFloat = two ? 0 : -4
            let a = angle * .pi / 180
            printPaw((16 + cos(a) * position).rounded(), (16 + sin(a) * position).rounded(), two ? 12 : 16)
        }
    }
}
