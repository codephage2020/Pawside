import CoreGraphics

struct Perch {
    static func choose(visible: CGRect, size: CGSize, obstacles: [CGRect],
                       near: CGPoint, previous: CGRect?, field: CGRect? = nil) -> CGRect? {
        let bounds = visible.insetBy(dx: 12, dy: 12)
        guard size.width > 0, size.height > 0, !bounds.isEmpty,
              size.width <= bounds.width, size.height <= bounds.height else { return nil }

        let blocked = obstacles.filter { $0.intersects(bounds) }
        func fits(_ frame: CGRect) -> Bool {
            bounds.contains(frame) && !blocked.contains(where: frame.intersects)
        }
        let left = bounds.minX, right = bounds.maxX - size.width
        let bottom = bounds.minY, top = bounds.maxY - size.height
        // In each gap, try the position aligned with the insertion point as
        // well as the edges. This lets the pets sit right above a long field.
        var xs = [left, right, min(right, max(left, near.x - size.width/2))]
        var ys = [bottom, top, min(top, max(bottom, near.y - size.height/2))]
        for rect in blocked {
            xs += [rect.minX - size.width, rect.maxX]
            ys += [rect.minY - size.height, rect.maxY]
        }
        func cost(_ frame: CGRect) -> CGFloat {
            let dx = max(0, frame.minX - near.x, near.x - frame.maxX)
            let dy = max(0, frame.minY - near.y, near.y - frame.maxY)
            let centre = hypot(frame.midX - near.x, frame.midY - near.y)
            var value = 0.6 * hypot(dx,dy) + 0.4 * centre
            if let field {
                // When an IME occupies the space just above the box, favour
                // its other edges over stacking on top of the candidate list.
                let xGap = max(0, field.minX - frame.maxX, frame.minX - field.maxX)
                let yGap = max(0, field.minY - frame.maxY, frame.minY - field.maxY)
                value += 2.5 * hypot(xGap, yGap)
            }
            if frame.minY >= near.y {value -= 9}
            return value
        }
        var best: CGRect?
        var score = CGFloat.infinity
        let rows = Set(ys.filter { $0 >= bottom && $0 <= top }).sorted()
        for x in Set(xs.filter { $0 >= left && $0 <= right }).sorted() {
            for y in rows {
                let frame = CGRect(origin: CGPoint(x: x, y: y), size: size)
                guard fits(frame) else { continue }
                let value = cost(frame)
                if value < score {score = value; best = frame}
            }
        }
        // A moving caret or a disappearing candidate list should not make
        // everyone shuffle. A newly focused field still wins over a stale seat.
        if let previous, previous.size == size, fits(previous), cost(previous) <= score + 38 {
            return previous
        }
        return best
    }
}
