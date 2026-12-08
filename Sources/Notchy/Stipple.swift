import SwiftUI

/// A picture made of a couple of thousand dots, dense where the shape is and thinning into dust around it, like a
/// stippled engraving, with short streaks where the dots seem to rush along it. Each Settings card has one. It holds
/// still: the dots are worked out once per shape and drawn in a few fills, so Settings costs nothing while it's open.
struct Stipple: View {
    enum Shape: CaseIterable { case island, stack, swipe, ripple, burst, spiral }

    let shape: Shape
    /// 0…1: how strongly the dots show.
    var glow: Double = 1

    var body: some View {
        Canvas { context, size in draw(in: &context, size: size) }
    }

    /// Dots are gathered into one path per color and brightness step, so a frame is a couple of dozen fills
    /// instead of thousands.
    private static let levels = 8

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let side = min(size.width, size.height)
        let origin = CGPoint(x: (size.width - side) / 2, y: (size.height - side) / 2)
        let strength = 0.55 + 0.45 * glow
        // The way everything streams: up and to the right, like the reference's leaves.
        let flow = CGVector(dx: 0.03 * side, dy: -0.012 * side)
        var fills = Array(repeating: Path(), count: Self.palette.count * Self.levels)
        var streaks = fills
        for dot in Self.dots(for: shape) {
            // Each dot sits somewhere along its own short run with the flow, brighter mid-run, which scatters the
            // picture's light the way a moment of motion would.
            let phase = dot.seed
            let fade = sin(.pi * phase)
            let point = CGPoint(x: origin.x + dot.x * side + flow.dx * (phase - 0.5) * dot.drift,
                                y: origin.y + dot.y * side + flow.dy * (phase - 0.5) * dot.drift)
            let alpha = dot.opacity * (0.35 + 0.65 * fade)
            let level = min(Self.levels - 1, Int(alpha * Double(Self.levels)))
            let bucket = dot.tone * Self.levels + level
            let r = dot.radius * side / 220
            // Square, like a screen's pixels: at this size it reads the same as a round dot and draws far faster.
            fills[bucket].addRect(CGRect(x: point.x - r, y: point.y - r, width: r * 2, height: r * 2))
            if dot.streak {
                // A short dash trailing behind the dot, the way fast pixels smear.
                streaks[bucket].move(to: point)
                streaks[bucket].addLine(to: CGPoint(x: point.x - flow.dx * 0.35, y: point.y - flow.dy * 0.35))
            }
        }
        let width = side / 220 * 0.9
        for (bucket, path) in fills.enumerated() where !path.isEmpty {
            let color = Self.palette[bucket / Self.levels]
            let alpha = (Double(bucket % Self.levels) + 0.5) / Double(Self.levels) * strength
            context.fill(path, with: .color(color.opacity(alpha)))
            if !streaks[bucket].isEmpty {
                context.stroke(streaks[bucket], with: .color(color.opacity(alpha * 0.55)), lineWidth: width)
            }
        }
    }

    /// Orange, amber, and a pale highlight for the sparks.
    private static let palette = [Theme.accent, Color(red: 1, green: 0.66, blue: 0.3), Color(red: 1, green: 0.86, blue: 0.7)]

    private struct Dot {
        var x: CGFloat, y: CGFloat, radius: CGFloat, opacity: Double
        /// Index into `palette`.
        var tone: Int
        var seed: Double, drift: CGFloat, streak: Bool, spark: Bool
    }

    @MainActor private static var cache: [Shape: [Dot]] = [:]

    @MainActor private static func dots(for shape: Shape) -> [Dot] {
        if let dots = cache[shape] { return dots }
        var random = SeededRandom(seed: UInt64(Shape.allCases.firstIndex(of: shape)! + 1) * 0x9E37_79B9)
        var dots: [Dot] = []
        var tries = 0
        while dots.count < 1800, tries < 120_000 {
            tries += 1
            let x = random.next(), y = random.next()
            let density = Self.density(shape, x, y)
            // Mostly the shape, plus a faint dust so the picture fades out instead of stopping at an edge.
            guard random.next() < density * 0.95 + 0.012 else { continue }
            let spark = density > 0.75 && random.next() < 0.1
            let mix = random.next()
            dots.append(Dot(x: x, y: y,
                            radius: spark ? 1.25 : 0.4 + 0.6 * density * random.next(),
                            opacity: spark ? 1 : 0.25 + 0.65 * density,
                            tone: spark ? 2 : mix < 0.65 ? 0 : 1,
                            seed: Double(random.next()),
                            drift: 0.4 + 1.2 * random.next(),
                            streak: density > 0.35 && random.next() < 0.22,
                            spark: spark))
        }
        cache[shape] = dots
        return dots
    }

    /// How much of the shape is at (x, y) in the unit square, 0…1.
    private static func density(_ shape: Shape, _ x: CGFloat, _ y: CGFloat) -> CGFloat {
        func near(_ distance: CGFloat, _ width: CGFloat) -> CGFloat { exp(-(distance * distance) / (width * width)) }
        switch shape {
        case .island:
            // The island hanging under the top edge, its outline densest, with dust settling below.
            let box = roundedBoxDistance(x - 0.5, y - 0.3, halfWidth: 0.3, halfHeight: 0.11, radius: 0.11)
            let outline = near(box, 0.022)
            let inside = box < 0 ? 0.28 : 0
            let fall = y > 0.42 ? near(x - 0.5, 0.18) * near(y - 0.55, 0.2) * 0.35 : 0
            return min(1, max(outline, inside, fall))
        case .stack:
            // Three cards fanned out, the front one fullest.
            var best: CGFloat = 0
            for (i, offset) in [0.0, 0.09, 0.18].enumerated() {
                let box = roundedBoxDistance(x - (0.4 + offset), y - (0.62 - offset), halfWidth: 0.24, halfHeight: 0.17, radius: 0.04)
                let weight: CGFloat = [1, 0.7, 0.45][i]
                best = max(best, near(box, 0.02) * weight, box < 0 && i == 0 ? 0.18 : 0)
            }
            return best
        case .swipe:
            // Two fingers' trails curving down, brightest at their heads.
            var best: CGFloat = 0
            for lane in [-0.09, 0.09] as [CGFloat] {
                let center = 0.5 + lane + 0.16 * sin((y - 0.15) * 2.4)
                let progress = min(max((y - 0.12) / 0.72, 0), 1)
                let width = 0.012 + 0.03 * progress
                best = max(best, near(x - center, width) * (0.25 + 0.75 * progress) * (y < 0.88 ? 1 : 0))
            }
            return best
        case .ripple:
            // Rings spreading from a point near the bottom left, fading as they go.
            let d = hypot(x - 0.28, y - 0.72)
            let ring = abs(sin(d * 24)) < 0.2 ? 1.0 : 0.0
            return d < 0.06 ? 1 : ring * max(0, 1 - d * 1.35) + near(d, 0.05) * 0.6
        case .burst:
            // An eight-armed spark, like an agent's asterisk.
            let dx = x - 0.5, dy = y - 0.52
            let d = hypot(dx, dy)
            let angle = atan2(dy, dx)
            let arm = abs(sin(angle * 4))
            let rays = near(arm, 0.09 + d * 0.25) * max(0, 1 - d * 2.3)
            return min(1, rays + near(d, 0.05))
        case .spiral:
            // Two arms winding out of a bright core.
            let dx = x - 0.5, dy = y - 0.5
            let d = hypot(dx, dy)
            guard d > 0.005 else { return 1 }
            let angle = atan2(dy, dx)
            var best: CGFloat = 0
            for arm in [0, CGFloat.pi] {
                let phase = angle - arm - log(d / 0.04) / 0.28
                let wrapped = abs(remainder(phase, 2 * .pi))
                best = max(best, near(wrapped, 0.4) * max(0, 1 - d * 2.2))
            }
            return min(1, best + near(d, 0.06))
        }
    }

    /// Signed distance from a point to a rounded rectangle centered on the origin.
    private static func roundedBoxDistance(_ x: CGFloat, _ y: CGFloat, halfWidth: CGFloat, halfHeight: CGFloat, radius: CGFloat) -> CGFloat {
        let qx = abs(x) - halfWidth + radius, qy = abs(y) - halfHeight + radius
        return hypot(max(qx, 0), max(qy, 0)) + min(max(qx, qy), 0) - radius
    }
}

/// Same dots every launch, so each card keeps its picture.
private struct SeededRandom {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> CGFloat {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return CGFloat(state >> 11) / CGFloat(1 << 53)
    }
}
