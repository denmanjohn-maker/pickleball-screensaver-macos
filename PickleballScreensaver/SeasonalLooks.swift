import AppKit

// MARK: - Midnight Rally, Lucky Bounce and Harvest Rally
// The drawing for New Year's, St. Patrick's Day and Thanksgiving. HolidayEffects
// owns the state (sky particles, fireworks, bursts, time) and calls these from
// the same passes as the older holidays; like them, nothing here mutates.

extension HolidayEffects {
    // MARK: Shapes

    /// A three-leaf clover: heart leaves meeting at `center`, over a curved
    /// stem (left off where something else is the stem). It reaches about
    /// 1.75 × `size` up and 1.7 × `size` down.
    static func shamrockPath(center: CGPoint, size: CGFloat, rotation: CGFloat = 0, stem: Bool = true) -> CGPath {
        let t = CGAffineTransform(translationX: center.x, y: center.y).rotated(by: rotation)
        let path = CGMutablePath()
        if stem {
            // The stem first, wound the same way as the hearts so overlaps stay filled
            path.move(to: CGPoint(x: -0.10 * size, y: 0), transform: t)
            path.addLine(to: CGPoint(x: 0.10 * size, y: 0), transform: t)
            path.addQuadCurve(to: CGPoint(x: 0.42 * size, y: -1.62 * size),
                              control: CGPoint(x: 0.10 * size, y: -1.0 * size), transform: t)
            path.addLine(to: CGPoint(x: 0.18 * size, y: -1.72 * size), transform: t)
            path.addQuadCurve(to: CGPoint(x: -0.10 * size, y: 0),
                              control: CGPoint(x: -0.12 * size, y: -1.0 * size), transform: t)
            path.closeSubpath()
        }
        for leaf in 0..<3 {
            let a = CGFloat.pi / 2 + CGFloat(leaf) * .pi * 2 / 3
            let c = CGPoint(x: cos(a) * size * 0.86, y: sin(a) * size * 0.86)
            path.addPath(heartPath(center: c, size: size * 0.86, rotation: a - .pi / 2), transform: t)
        }
        return path
    }

    /// The right half of a maple leaf, tip to stem, in units of its half-height.
    private static let mapleHalf: [(CGFloat, CGFloat)] = [
        (0, 1), (0.16, 0.66), (0.36, 0.76), (0.29, 0.30), (0.56, 0.54), (0.62, 0.38), (0.96, 0.42),
        (0.82, 0.18), (0.94, 0.06), (0.42, -0.30), (0.50, -0.50), (0.07, -0.44), (0.05, -0.98),
    ]
    private static let mapleOutline: [(CGFloat, CGFloat)] =
        mapleHalf + mapleHalf.dropFirst().reversed().map { (-$0.0, $0.1) }

    /// A maple leaf; `size` is its half-height and `turn` (-1...1) narrows it
    /// as it tumbles.
    static func maplePath(center: CGPoint, size: CGFloat, rotation: CGFloat = 0, turn: CGFloat = 1) -> CGPath {
        let t = CGAffineTransform(translationX: center.x, y: center.y).rotated(by: rotation)
            .scaledBy(x: size * turn, y: size)
        let path = CGMutablePath()
        path.addLines(between: mapleOutline.map { CGPoint(x: $0.0, y: $0.1) }, transform: t)
        path.closeSubpath()
        return path
    }

    /// A maple leaf lying on the court, in feet for `courtShape`.
    private func mapleFeet(size: CGFloat, rotation: CGFloat) -> [(CGFloat, CGFloat)] {
        Self.mapleOutline.map { x, y in
            ((x * cos(rotation) - y * sin(rotation)) * size, (x * sin(rotation) + y * cos(rotation)) * size)
        }
    }

    /// A shamrock lying on the court; `flip` turns it to face the far side.
    private func courtShamrock(_ project: (Vec3) -> CGPoint, center: Vec3, size: CGFloat, flip: Bool) -> CGPath {
        let path = CGMutablePath()
        let up: CGFloat = flip ? -1 : 1
        // Wound like the hearts below, so overlaps stay filled
        let stem: [(CGFloat, CGFloat)] = [(-0.10, 0), (0.10, 0), (0.16, -0.9), (0.42, -1.62), (0.18, -1.72), (-0.06, -0.9)]
        path.addPath(courtShape(project, center: center, stem.map { ($0.0 * size * up, $0.1 * size * up) }))
        for leaf in 0..<3 {
            let a = CGFloat(leaf) * .pi * 2 / 3
            let heart = heartFeet(size: size * 0.8).map { x, y -> (CGFloat, CGFloat) in
                let ly = y + size * 0.84
                return ((x * cos(a) - ly * sin(a)) * up, (x * sin(a) + ly * cos(a)) * up)
            }
            path.addPath(courtShape(project, center: center, heart))
        }
        return path
    }

    // MARK: Palettes

    /// Champagne gold, silver, rose gold, ice.
    func toastColor(_ i: Int, _ alpha: CGFloat) -> CGColor {
        switch ((i % 4) + 4) % 4 {
        case 0: return rgb(1, 0.80, 0.32, alpha)
        case 1: return rgb(0.92, 0.94, 1, alpha)
        case 2: return rgb(1, 0.62, 0.56, alpha)
        default: return rgb(0.60, 0.80, 1, alpha)
        }
    }

    /// Orange, crimson, gold, russet.
    func leafColor(_ i: Int, _ alpha: CGFloat) -> CGColor {
        switch ((i % 4) + 4) % 4 {
        case 0: return rgb(0.93, 0.45, 0.10, alpha)
        case 1: return rgb(0.78, 0.15, 0.12, alpha)
        case 2: return rgb(0.96, 0.72, 0.20, alpha)
        default: return rgb(0.60, 0.28, 0.10, alpha)
        }
    }

    private func clover(_ alpha: CGFloat) -> CGColor { rgb(0.20, 0.78, 0.35, alpha) }
    private func coinGold(_ alpha: CGFloat) -> CGColor { rgb(1, 0.82, 0.25, alpha) }

    // MARK: Sky

    /// Confetti tumbling down between the fireworks.
    func drawConfetti(_ ctx: CGContext, pt: (CGFloat, CGFloat) -> CGPoint, height h: CGFloat) {
        for p in sky {
            let c = pt(p.x + sin(time * 1.1 + p.phase) * 0.010, p.y)
            let w = max(1.5, p.size * h), turn = cos(time * 3 + p.phase * 3)
            let a = p.phase + time * 0.9
            // A flat strip seen edge-on as it tumbles
            let u = CGPoint(x: cos(a) * w, y: sin(a) * w)
            let v = CGPoint(x: -sin(a) * w * 0.55 * turn, y: cos(a) * w * 0.55 * turn)
            ctx.setFillColor(toastColor(p.tint, 0.55 + 0.35 * abs(turn)))
            ctx.move(to: CGPoint(x: c.x - u.x - v.x, y: c.y - u.y - v.y))
            ctx.addLine(to: CGPoint(x: c.x + u.x - v.x, y: c.y + u.y - v.y))
            ctx.addLine(to: CGPoint(x: c.x + u.x + v.x, y: c.y + u.y + v.y))
            ctx.addLine(to: CGPoint(x: c.x - u.x + v.x, y: c.y - u.y + v.y))
            ctx.closePath()
            ctx.fillPath()
        }
    }

    func drawFallingLeaves(_ ctx: CGContext, pt: (CGFloat, CGFloat) -> CGPoint, height h: CGFloat) {
        for p in sky {
            let sway = sin(time * 0.9 + p.phase)
            let c = pt(p.x + sway * 0.022, p.y)
            let turn = 0.45 + 0.55 * abs(cos(time * 0.8 + p.phase * 2))
            ctx.setFillColor(leafColor(p.tint, 0.62))
            ctx.addPath(Self.maplePath(center: c, size: p.size * h, rotation: p.phase + sway * 0.6, turn: turn))
            ctx.fillPath()
        }
    }

    func drawDriftingClovers(_ ctx: CGContext, pt: (CGFloat, CGFloat) -> CGPoint, height h: CGFloat) {
        for p in sky {
            let c = pt(p.x + sin(time * 0.8 + p.phase) * 0.014, p.y)
            ctx.setFillColor(p.tint == 0 ? coinGold(0.45) : rgb(0.25, 0.80, 0.42, 0.42))
            ctx.addPath(Self.shamrockPath(center: c, size: p.size * h, rotation: p.phase + sin(time * 0.7 + p.phase) * 0.4))
            ctx.fillPath()
        }
    }

    /// Lucky Bounce's rainbow, arching behind the court and fading toward the
    /// ground. It never moves, so it is part of the cached background.
    static func drawRainbow(_ ctx: CGContext, bounds: CGRect) {
        let h = bounds.height
        let center = CGPoint(x: bounds.minX + 0.69 * bounds.width, y: bounds.minY + 0.10 * h)
        let outer = h * 0.80, band = h * 0.021
        let colors: [(CGFloat, CGFloat, CGFloat)] = [
            (0.95, 0.25, 0.25), (1, 0.55, 0.20), (1, 0.88, 0.30), (0.30, 0.85, 0.40),
            (0.25, 0.65, 1), (0.40, 0.40, 0.95), (0.70, 0.40, 0.90),
        ]
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.clip(to: CGRect(x: center.x - outer, y: center.y, width: outer * 2, height: outer))
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        ctx.setLineWidth(band + 0.5)
        for (i, c) in colors.enumerated() {
            ctx.setStrokeColor(CGColor(red: c.0, green: c.1, blue: c.2, alpha: 0.30))
            let r = outer - band * (CGFloat(i) + 0.5)
            ctx.strokeEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
        }
        // Erase toward the ground
        ctx.setBlendMode(.destinationOut)
        if let fade = CGGradient(colorsSpace: RenderCache.sRGB,
                                 colors: [CGColor(red: 0, green: 0, blue: 0, alpha: 1),
                                          CGColor(red: 0, green: 0, blue: 0, alpha: 0)] as CFArray,
                                 locations: [0, 1]) {
            ctx.drawLinearGradient(fade, start: center, end: CGPoint(x: center.x, y: center.y + outer * 0.8),
                                   options: [])
        }
        ctx.endTransparencyLayer()
    }

    // MARK: Court decals (static, drawn into the cached court)

    /// `count` spots spread over both sides' service boxes: jittered grid
    /// cells, so decals never pile up.
    private func serviceBoxSpots(perSide columns: Int, rows: Int, salt: Int) -> [(spot: Vec3, index: Int, far: Bool)] {
        var spots: [(spot: Vec3, index: Int, far: Bool)] = []
        for i in 0..<(columns * rows * 2) {
            let far = i >= columns * rows
            let cell = i % (columns * rows)
            let u = (CGFloat(cell % columns) + 0.25 + 0.5 * holidayHash(i, salt)) / CGFloat(columns)
            let v = (CGFloat(cell / columns) + 0.25 + 0.5 * holidayHash(i, salt + 1)) / CGFloat(rows)
            let z = far ? Court.kitchenFarZ + v * (1 - Court.kitchenFarZ) : v * Court.kitchenNearZ
            spots.append((Vec3(x: -0.94 + 1.88 * u, y: 0, z: z), i, far))
        }
        return spots
    }

    /// Midnight Rally: a clock face across the kitchen, a breath before twelve,
    /// and confetti on the service boxes.
    func drawMidnightCourt(_ ctx: CGContext, project: (Vec3) -> CGPoint) {
        let center = Vec3(x: 0, y: 0, z: 0.5)
        func ring(_ r: CGFloat) -> CGPath {
            courtShape(project, center: center, (0..<72).map { i in
                let a = CGFloat(i) / 72 * .pi * 2
                return (cos(a) * r, sin(a) * r)
            })
        }
        /// A bar from `r0` to `r1` feet along clock angle `a` (0 = twelve, at the far side).
        func bar(_ a: CGFloat, _ r0: CGFloat, _ r1: CGFloat, half: CGFloat) -> CGPath {
            let d = (sin(a), cos(a)), n = (cos(a) * half, -sin(a) * half)
            return courtShape(project, center: center, [
                (d.0 * r0 - n.0, d.1 * r0 - n.1), (d.0 * r1 - n.0, d.1 * r1 - n.1),
                (d.0 * r1 + n.0, d.1 * r1 + n.1), (d.0 * r0 + n.0, d.1 * r0 + n.1),
            ])
        }
        ctx.setFillColor(rgb(0.02, 0.02, 0.06, 0.45))
        ctx.addPath(ring(6.4))
        ctx.fillPath()
        ctx.setStrokeColor(rgb(1, 0.84, 0.42, 0.75))
        ctx.setLineWidth(2)
        ctx.addPath(ring(6.4))
        ctx.strokePath()
        ctx.setFillColor(rgb(1, 0.84, 0.42, 0.75))
        for hour in 0..<12 {
            let quarter = hour.isMultiple(of: 3)
            ctx.addPath(bar(CGFloat(hour) * .pi / 6, quarter ? 4.7 : 5.2, 5.9, half: quarter ? 0.20 : 0.11))
        }
        ctx.fillPath()
        // Two minutes to midnight
        ctx.setFillColor(rgb(1, 0.95, 0.80, 0.85))
        ctx.addPath(bar(-0.02, -0.7, 3.2, half: 0.20))
        ctx.fillPath()
        ctx.addPath(bar(-0.21, -0.7, 4.9, half: 0.13))
        ctx.fillPath()

        for (c, i, _) in serviceBoxSpots(perSide: 6, rows: 4, salt: 101) {
            let a = holidayHash(i, 103) * .pi, long = 0.42, wide = 0.17
            ctx.setFillColor(toastColor(i, 0.55))
            ctx.addPath(courtShape(project, center: c, [(-long, -wide), (long, -wide), (long, wide), (-long, wide)]
                .map { (x: CGFloat, y: CGFloat) in (x * cos(a) - y * sin(a), x * sin(a) + y * cos(a)) }))
            ctx.fillPath()
        }
    }

    /// Harvest Rally: a gingham tablecloth on the kitchen and maple leaves
    /// blown across the service boxes.
    func drawHarvestCourt(_ ctx: CGContext, project: (Vec3) -> CGPoint) {
        func quad(_ x0: CGFloat, _ x1: CGFloat, _ z0: CGFloat, _ z1: CGFloat) {
            ctx.move(to: project(Vec3(x: x0, y: 0, z: z0)))
            ctx.addLine(to: project(Vec3(x: x1, y: 0, z: z0)))
            ctx.addLine(to: project(Vec3(x: x1, y: 0, z: z1)))
            ctx.addLine(to: project(Vec3(x: x0, y: 0, z: z1)))
            ctx.closePath()
            ctx.fillPath()
        }
        // Checks of about 1.5 ft, every other column and row dyed; where a
        // column crosses a row the cloth is darker.
        ctx.setFillColor(rgb(0.62, 0.12, 0.10, 0.42))
        let z0 = Court.kitchenNearZ, depth = Court.kitchenFarZ - Court.kitchenNearZ
        for c in stride(from: 0, to: 14, by: 2) {
            quad(-1 + CGFloat(c) / 7, -1 + CGFloat(c + 1) / 7, z0, z0 + depth)
        }
        for r in stride(from: 0, to: 9, by: 2) {
            quad(-1, 1, z0 + depth * CGFloat(r) / 9, z0 + depth * CGFloat(r + 1) / 9)
        }
        for (c, i, _) in serviceBoxSpots(perSide: 4, rows: 3, salt: 111) {
            ctx.setFillColor(leafColor(Int(holidayHash(i, 115) * 4), 0.72))
            ctx.addPath(courtShape(project, center: c, mapleFeet(size: 0.85 + 0.5 * holidayHash(i, 113),
                                                                 rotation: holidayHash(i, 114) * .pi * 2)))
            ctx.fillPath()
        }
    }

    /// Lucky Bounce: a big shamrock on each side of the net, little ones beyond.
    func drawLuckyCourt(_ ctx: CGContext, project: (Vec3) -> CGPoint) {
        let nearMid = (Court.kitchenNearZ + 0.5) / 2, farMid = (Court.kitchenFarZ + 0.5) / 2
        for (z, flip) in [(nearMid, false), (farMid, true)] {
            ctx.setFillColor(rgb(0.02, 0.42, 0.18, 0.80))
            ctx.addPath(courtShamrock(project, center: Vec3(x: 0, y: 0, z: z), size: 1.65, flip: flip))
            ctx.fillPath()
        }
        for (c, i, far) in serviceBoxSpots(perSide: 4, rows: 3, salt: 121) {
            ctx.setFillColor(i % 5 == 0 ? coinGold(0.55) : rgb(0.35, 0.88, 0.48, 0.38))
            ctx.addPath(courtShamrock(project, center: c, size: 0.42 + 0.22 * holidayHash(i, 123), flip: far))
            ctx.fillPath()
        }
    }

    // MARK: Net

    /// The still part of the new holidays' net decor: the swagged garland.
    func drawGarland(_ ctx: CGContext, holiday: Holiday, top: (CGFloat, CGFloat) -> CGPoint, scale: CGFloat) {
        let swags = 8
        ctx.setLineCap(.round)
        ctx.setLineWidth(max(1, scale * 0.0026))
        ctx.setStrokeColor(holiday == .newYear ? rgb(1, 0.82, 0.38, 0.95)
                           : holiday == .thanksgiving ? rgb(0.48, 0.27, 0.10, 0.95) : rgb(0.10, 0.60, 0.26, 0.95))
        ctx.move(to: top(-1, 0.1))
        for i in 0..<swags {
            let a = -1 + 2 * CGFloat(i) / CGFloat(swags), b = -1 + 2 * CGFloat(i + 1) / CGFloat(swags)
            ctx.addQuadCurve(to: top(b, 0.1), control: top((a + b) / 2, 1.1))
        }
        ctx.strokePath()
    }

    /// Ornaments swinging from the garland.
    func drawNetOrnaments(_ ctx: CGContext, holiday: Holiday, top: (CGFloat, CGFloat) -> CGPoint, scale: CGFloat) {
        let n = 15
        for i in 0..<n {
            let wx = -0.94 + 1.88 * CGFloat(i) / CGFloat(n - 1)
            let c = top(wx, 0.62), swing = sin(time * 1.5 + CGFloat(i)) * 0.18
            let even = i.isMultiple(of: 2)
            switch holiday {
            case .newYear:
                // Twinkling four-point stars
                let twinkle = 0.55 + 0.45 * sin(time * 3 + CGFloat(i) * 1.9)
                ctx.setFillColor(toastColor(even ? 0 : 1, 0.55 + 0.45 * twinkle))
                ctx.addPath(Self.starPath(center: c, radius: scale * (0.008 + 0.005 * twinkle), points: 4, inner: 0.30))
                ctx.fillPath()
            case .thanksgiving where even:
                ctx.setFillColor(leafColor(i / 2, 1))
                ctx.addPath(Self.maplePath(center: c, size: scale * 0.011, rotation: .pi + swing))
                ctx.fillPath()
            case .thanksgiving:
                // An ear of corn in its husk
                let r = scale * 0.0042, tall = scale * 0.0095
                ctx.saveGState()
                ctx.translateBy(x: c.x, y: c.y)
                ctx.rotate(by: swing)
                ctx.setFillColor(rgb(1, 0.80, 0.25))
                ctx.fillEllipse(in: CGRect(x: -r, y: -tall, width: r * 2, height: tall * 2))
                ctx.setFillColor(rgb(0.45, 0.60, 0.20))
                for side: CGFloat in [-1, 1] {
                    ctx.move(to: CGPoint(x: 0, y: tall * 1.1))
                    ctx.addQuadCurve(to: CGPoint(x: side * r * 0.9, y: -tall * 0.35),
                                     control: CGPoint(x: side * r * 2.2, y: tall * 0.5))
                    ctx.addLine(to: CGPoint(x: 0, y: tall * 0.5))
                    ctx.closePath()
                }
                ctx.fillPath()
                ctx.restoreGState()
            default:
                if even {
                    ctx.setFillColor(clover(1))
                    ctx.addPath(Self.shamrockPath(center: c, size: scale * 0.0068, rotation: swing))
                    ctx.fillPath()
                } else {
                    drawCoin(ctx, center: c, radius: scale * 0.0058, turn: cos(time * 1.3 + CGFloat(i)), clover: false)
                }
            }
        }
    }

    // MARK: Bursts

    /// Confetti popping off the floor (or leaves, or coins), each on its own arc.
    private func popped(_ burst: HolidayBurst, count: Int, reach: CGFloat, height: CGFloat, k: CGFloat,
                        _ body: (Int, Vec3) -> Void) {
        for i in 0..<count {
            let a = burst.spin + CGFloat(i) * .pi * 2 / CGFloat(count)
            let throwing = 0.65 + 0.7 * holidayHash(i, 131)
            let d = reach * throwing * smoothstep(min(1, k * 1.3))
            let lift = 4 * k * (1 - k) * height * throwing
            body(i, Vec3(x: burst.position.x + cos(a) * d / Court.ftPerX, y: lift / Court.ftPerY,
                         z: burst.position.z + sin(a) * d / Court.ftPerZ))
        }
    }

    private func floorRing(_ burst: HolidayBurst, radius: CGFloat, project: (Vec3) -> CGPoint) -> CGPath {
        courtShape(project, center: Vec3(x: burst.position.x, y: 0, z: burst.position.z), (0..<28).map { i in
            let a = CGFloat(i) / 28 * .pi * 2
            return (cos(a) * radius, sin(a) * radius)
        })
    }

    /// Bounce: a gold ring and a confetti pop. Contact: champagne fizz.
    func drawToastBurst(_ ctx: CGContext, _ burst: HolidayBurst, k: CGFloat, fade: CGFloat,
                        project: (Vec3) -> CGPoint, pixelsPerFoot: (Vec3) -> CGFloat) {
        if burst.bounce {
            ctx.setStrokeColor(rgb(1, 0.84, 0.42, 0.8 * fade))
            ctx.setLineWidth(1.8)
            ctx.addPath(floorRing(burst, radius: 0.3 + 1.6 * smoothstep(k), project: project))
            ctx.strokePath()
            popped(burst, count: 14, reach: 1.7, height: 2.2, k: k) { i, p in
                let c = project(p), s = pixelsPerFoot(p) * 0.13, turn = cos(k * 16 + CGFloat(i))
                let a = burst.spin + CGFloat(i) + k * 6
                let t = CGAffineTransform(translationX: c.x, y: c.y).rotated(by: a)
                ctx.setFillColor(toastColor(i, 0.95 * fade))
                ctx.addPath(CGPath(rect: CGRect(x: -s, y: -s * 0.6 * abs(turn), width: s * 2, height: s * 1.2 * abs(turn)),
                                   transform: [t]))
                ctx.fillPath()
            }
            return
        }
        let c = project(burst.position), foot = pixelsPerFoot(burst.position)
        for i in 0..<9 {
            // Bubbles wobble up from the paddle, the small ones fastest
            let small = holidayHash(i, 132)
            let r = max(0.8, foot * (0.13 - 0.07 * small))
            let x = c.x + (holidayHash(i, 133) - 0.5) * foot * 1.2 + sin(k * 9 + CGFloat(i)) * foot * 0.10
            let y = c.y + foot * (0.2 + (1.2 + 1.6 * small) * k)
            ctx.setFillColor(rgb(1, 0.90, 0.60, 0.55 * fade))
            ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            ctx.setFillColor(rgb(1, 1, 1, 0.9 * fade))
            ctx.fillEllipse(in: CGRect(x: x - r * 0.5, y: y + r * 0.1, width: r * 0.6, height: r * 0.6))
        }
        ctx.setFillColor(rgb(1, 0.95, 0.75, fade))
        ctx.addPath(Self.starPath(center: c, radius: foot * (0.25 + 0.55 * k), points: 4, inner: 0.20, rotation: k))
        ctx.fillPath()
    }

    /// Bounce: a scatter of leaves around a cranberry splash. Contact: a turkey
    /// feather in the hitter's color rocks its way down.
    func drawHarvestBurst(_ ctx: CGContext, _ burst: HolidayBurst, team: NSColor, k: CGFloat, fade: CGFloat,
                          project: (Vec3) -> CGPoint, pixelsPerFoot: (Vec3) -> CGFloat) {
        if burst.bounce {
            let grow = 0.3 + 0.45 * smoothstep(min(1, k * 3))
            ctx.setFillColor(rgb(0.85, 0.08, 0.20, 0.45 * fade))
            ctx.addPath(courtShape(project, center: Vec3(x: burst.position.x, y: 0, z: burst.position.z),
                                   (0..<16).map { i in
                let t = CGFloat(i) / 16 * .pi * 2
                let r = grow * (0.65 + 0.4 * holidayHash(i + Int(burst.spin * 10), 134))
                return (cos(t) * r, sin(t) * r)
            }))
            ctx.fillPath()
            popped(burst, count: 8, reach: 1.9, height: 1.5, k: k) { i, p in
                ctx.setFillColor(leafColor(i, 0.95 * fade))
                ctx.addPath(Self.maplePath(center: project(p), size: pixelsPerFoot(p) * 0.34,
                                           rotation: burst.spin + CGFloat(i) + k * 3,
                                           turn: 0.4 + 0.6 * abs(cos(k * 6 + CGFloat(i)))))
                ctx.fillPath()
            }
            return
        }
        let rock = sin(k * 9)
        let c = project(burst.position), foot = pixelsPerFoot(burst.position)
        ctx.saveGState()
        ctx.translateBy(x: c.x + rock * foot * 0.5, y: c.y + foot * (0.5 - 1.3 * k))
        ctx.rotate(by: rock * 0.7)
        let len = foot * 0.75, wide = foot * 0.22
        ctx.setFillColor(team.withAlphaComponent(0.9 * fade).cgColor)
        ctx.move(to: CGPoint(x: 0, y: len))
        ctx.addQuadCurve(to: CGPoint(x: 0, y: -len * 0.6), control: CGPoint(x: wide * 2, y: 0))
        ctx.addQuadCurve(to: CGPoint(x: 0, y: len), control: CGPoint(x: -wide * 2, y: 0))
        ctx.fillPath()
        ctx.setStrokeColor(rgb(1, 0.95, 0.82, 0.9 * fade))
        ctx.setLineWidth(max(0.6, foot * 0.05))
        ctx.move(to: CGPoint(x: 0, y: len * 0.8))
        ctx.addLine(to: CGPoint(x: 0, y: -len))
        ctx.strokePath()
        ctx.restoreGState()
    }

    /// Bounce: a splash of gold coins. Contact: a shamrock springs up.
    func drawLuckyBurst(_ ctx: CGContext, _ burst: HolidayBurst, team: NSColor, k: CGFloat, fade: CGFloat,
                        project: (Vec3) -> CGPoint, pixelsPerFoot: (Vec3) -> CGFloat) {
        if burst.bounce {
            ctx.setStrokeColor(rgb(0.45, 1, 0.55, 0.65 * fade))
            ctx.setLineWidth(1.6)
            ctx.addPath(floorRing(burst, radius: 0.3 + 1.3 * smoothstep(k), project: project))
            ctx.strokePath()
            ctx.saveGState()
            ctx.setAlpha(fade)
            popped(burst, count: 8, reach: 1.6, height: 2.4, k: k) { i, p in
                drawCoin(ctx, center: project(p), radius: pixelsPerFoot(p) * 0.20,
                         turn: cos(k * 14 + CGFloat(i) * 1.7), clover: false)
            }
            ctx.restoreGState()
            return
        }
        let p = Vec3(x: burst.position.x, y: burst.position.y + k * 1.8 / Court.ftPerY, z: burst.position.z)
        ctx.setFillColor(team.withAlphaComponent(0.85 * fade).cgColor)
        ctx.addPath(Self.shamrockPath(center: project(p), size: pixelsPerFoot(p) * (0.20 + 0.25 * smoothstep(min(1, k * 3))),
                                      rotation: sin(k * 8) * 0.25))
        ctx.fillPath()
    }

    // MARK: Balls

    /// A mirror ball: silver facets turning with the spin, a few of them lit.
    func drawDiscoBall(_ ctx: CGContext, center p: CGPoint, radius r: CGFloat, spin: CGFloat) {
        glow(ctx, at: p, radius: r * 2.4, 1, 0.86, 0.50, alpha: 0.42)
        let body = CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)
        ctx.saveGState()
        ctx.addEllipse(in: body)
        ctx.clip()
        if let shade = CGGradient(colorsSpace: RenderCache.sRGB,
                                  colors: [rgb(1, 1, 1), rgb(0.78, 0.82, 0.92), rgb(0.36, 0.38, 0.55)] as CFArray,
                                  locations: [0, 0.45, 1]) {
            let hi = CGPoint(x: p.x - r * 0.35, y: p.y + r * 0.35)
            ctx.drawRadialGradient(shade, startCenter: hi, startRadius: 0, endCenter: p, endRadius: r * 1.1,
                                   options: [.drawsAfterEndLocation])
        }
        let rows = 6, turn = spin.truncatingRemainder(dividingBy: .pi * 2)
        for row in 0..<rows {
            let y0 = -1 + 2 * CGFloat(row) / CGFloat(rows), y1 = -1 + 2 * CGFloat(row + 1) / CGFloat(rows)
            let half = sqrt(max(0, 1 - pow((y0 + y1) / 2, 2)))
            for tile in 0..<12 {
                // Only facets on the front half of the turning ball
                let a = turn + CGFloat(tile) * .pi / 6 + CGFloat(row) * 0.26
                guard cos(a) > 0.05 else { continue }
                let flash = sin(time * 5 + holidayHash(row * 12 + tile, 141) * 40)
                guard flash > 0.35 else { continue }
                let x0 = sin(a - 0.23) * half, x1 = sin(a + 0.23) * half
                ctx.setFillColor(toastColor(tile + row, 0.75 * flash))
                ctx.fill(CGRect(x: p.x + min(x0, x1) * r, y: p.y + y0 * r, width: abs(x1 - x0) * r, height: (y1 - y0) * r))
            }
        }
        ctx.setStrokeColor(rgb(0.20, 0.22, 0.36, 0.55))
        ctx.setLineWidth(max(0.4, r * 0.05))
        for row in 1..<rows {
            let y = p.y + (-1 + 2 * CGFloat(row) / CGFloat(rows)) * r
            ctx.move(to: CGPoint(x: p.x - r, y: y))
            ctx.addLine(to: CGPoint(x: p.x + r, y: y))
        }
        ctx.strokePath()
        ctx.restoreGState()
        ctx.setStrokeColor(rgb(0.25, 0.26, 0.42, 0.8))
        ctx.setLineWidth(max(0.5, r * 0.07))
        ctx.strokeEllipse(in: body)
        let twinkle = 0.5 + 0.5 * sin(time * 7)
        ctx.setFillColor(rgb(1, 1, 1, 0.95))
        ctx.addPath(Self.starPath(center: CGPoint(x: p.x + r * 0.45, y: p.y + r * 0.5),
                                  radius: max(1.5, r * (0.45 + 0.45 * twinkle)), points: 4, inner: 0.18))
        ctx.fillPath()
    }

    /// A glossy cranberry with a leaf at its crown, tumbling with the spin.
    func drawCranberry(_ ctx: CGContext, center p: CGPoint, radius r: CGFloat, spin: CGFloat) {
        glow(ctx, at: p, radius: r * 2.2, 1, 0.50, 0.25, alpha: 0.40)
        let crown = CGPoint(x: p.x + sin(spin) * r * 0.95, y: p.y + cos(spin) * r * 0.95)
        ctx.setFillColor(rgb(0.45, 0.68, 0.22))
        ctx.addPath(Self.starPath(center: crown, radius: r * 0.75, points: 5, inner: 0.40, rotation: -spin))
        ctx.fillPath()
        let body = CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)
        ctx.saveGState()
        ctx.addEllipse(in: body)
        ctx.clip()
        if let shade = CGGradient(colorsSpace: RenderCache.sRGB,
                                  colors: [rgb(1, 0.45, 0.45), rgb(0.88, 0.08, 0.18), rgb(0.42, 0.01, 0.08)] as CFArray,
                                  locations: [0, 0.4, 1]) {
            let hi = CGPoint(x: p.x - r * 0.35, y: p.y + r * 0.35)
            ctx.drawRadialGradient(shade, startCenter: hi, startRadius: 0, endCenter: p, endRadius: r * 1.1,
                                   options: [.drawsAfterEndLocation])
        }
        ctx.restoreGState()
        ctx.setFillColor(rgb(1, 1, 1, 0.75))
        ctx.fillEllipse(in: CGRect(x: p.x - r * 0.58, y: p.y + r * 0.22, width: r * 0.46, height: r * 0.32))
        ctx.setStrokeColor(rgb(1, 0.85, 0.65, 0.75))
        ctx.setLineWidth(max(0.5, r * 0.08))
        ctx.strokeEllipse(in: body)
    }

    /// A gold coin; `turn` (-1...1) is how far it faces the viewer.
    func drawCoin(_ ctx: CGContext, center p: CGPoint, radius r: CGFloat, turn: CGFloat, clover: Bool) {
        let half = r * max(0.28, abs(turn))
        let face = CGRect(x: p.x - half, y: p.y - r, width: half * 2, height: r * 2)
        ctx.setFillColor(turn < 0 ? rgb(0.90, 0.62, 0.12) : rgb(1, 0.82, 0.25))
        ctx.fillEllipse(in: face)
        ctx.setStrokeColor(rgb(0.62, 0.38, 0.04))
        ctx.setLineWidth(max(0.5, r * 0.10))
        ctx.strokeEllipse(in: face)
        guard clover else { return }
        ctx.setStrokeColor(rgb(1, 0.95, 0.65, 0.9))
        ctx.setLineWidth(max(0.4, r * 0.08))
        ctx.strokeEllipse(in: face.insetBy(dx: half * 0.18, dy: r * 0.18))
        ctx.saveGState()
        ctx.translateBy(x: p.x, y: p.y)
        ctx.scaleBy(x: half / r, y: 1)
        ctx.setFillColor(rgb(0.05, 0.48, 0.20))
        ctx.addPath(Self.shamrockPath(center: CGPoint(x: 0, y: r * 0.04), size: r * 0.36))
        ctx.fillPath()
        ctx.restoreGState()
    }

    /// The lucky coin, flipping as it flies.
    func drawCoinBall(_ ctx: CGContext, center p: CGPoint, radius r: CGFloat, spin: CGFloat) {
        glow(ctx, at: p, radius: r * 2.4, 1, 0.85, 0.35, alpha: 0.45)
        drawCoin(ctx, center: p, radius: r * 1.1, turn: cos(spin), clover: true)
        let twinkle = 0.5 + 0.5 * sin(time * 6)
        ctx.setFillColor(rgb(1, 1, 0.92, 0.95))
        ctx.addPath(Self.starPath(center: CGPoint(x: p.x + r * 0.5, y: p.y + r * 0.6),
                                  radius: max(1.5, r * (0.35 + 0.45 * twinkle)), points: 4, inner: 0.2))
        ctx.fillPath()
    }

    // MARK: Trails

    /// Glitter shed by the mirror ball or the coin, spreading as it ages.
    func drawGlitter(_ ctx: CGContext, _ pt: HolidayTrailPoint, gold: Bool) {
        let c = pt.point, r = pt.radius * pt.frac
        let haze = pt.radius * (0.5 + 0.4 * pt.frac)
        ctx.setFillColor(gold ? rgb(0.35, 0.95, 0.45, 0.16 * pt.frac) : rgb(1, 0.86, 0.50, 0.18 * pt.frac))
        ctx.fillEllipse(in: CGRect(x: c.x - haze, y: c.y - haze, width: haze * 2, height: haze * 2))
        let spread = pt.radius * (0.6 + 1.6 * (1 - pt.frac))
        let jx = (holidayHash(pt.index, 151) - 0.5) * spread, jy = (holidayHash(pt.index, 152) - 0.5) * spread
        let twinkle = 0.5 + 0.5 * sin(time * 9 + CGFloat(pt.index) * 1.3)
        ctx.setFillColor(gold ? coinGold(0.9 * pt.frac) : toastColor(pt.index, 0.9 * pt.frac))
        ctx.addPath(Self.starPath(center: CGPoint(x: c.x + jx, y: c.y + jy), radius: max(0.8, r * (0.4 + 0.6 * twinkle)),
                                  points: 4, inner: 0.28))
        ctx.fillPath()
    }

    /// Little leaves caught in the cranberry's wake.
    func drawLeafTrail(_ ctx: CGContext, _ pt: HolidayTrailPoint) {
        guard pt.index.isMultiple(of: 2) else { return }
        let jy = (holidayHash(pt.index, 153) - 0.5) * pt.radius * 1.2
        ctx.setFillColor(leafColor(pt.index / 2, 0.75 * pt.frac))
        ctx.addPath(Self.maplePath(center: CGPoint(x: pt.point.x, y: pt.point.y + jy),
                                   size: pt.radius * (0.45 + 0.55 * pt.frac),
                                   rotation: CGFloat(pt.index) * 1.1 + time * 2))
        ctx.fillPath()
    }
}
