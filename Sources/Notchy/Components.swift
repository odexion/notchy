import AppKit
import SwiftUI

enum Resource {
    /// Looks in the app bundle, then in ./Resources when running from the command line.
    static func url(_ name: String, _ ext: String) -> URL? {
        if let url = Bundle.main.url(forResource: name, withExtension: ext) { return url }
        let local = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appending(path: "Resources/\(name).\(ext)")
        return FileManager.default.fileExists(atPath: local.path) ? local : nil
    }

    private static var images: [String: NSImage] = [:]

    static func image(_ name: String) -> NSImage? {
        if let image = images[name] { return image }
        guard let url = url(name, "svg"), let image = NSImage(contentsOf: url) else { return nil }
        image.isTemplate = true
        images[name] = image
        return image
    }
}

struct IconView: View {
    let icon: Icon

    var body: some View {
        switch icon {
        case .symbol(let name):
            Image(systemName: name).resizable().scaledToFit()
        case .asset(let name):
            if let image = Resource.image(name) {
                Image(nsImage: image).resizable().renderingMode(.template).scaledToFit()
            }
        case .battery(let level, let charging):
            BatteryGlyph(level: level, charging: charging)
        }
    }
}

/// A battery drawn to fit its space: a rounded case and a cap, filled to the real level. Green with a bolt while
/// charging, orange at 20% and under, otherwise the color it's given. The case stays gray so only the fill speaks.
struct BatteryGlyph: View {
    let level: Double
    let charging: Bool

    var body: some View {
        GeometryReader { geo in
            let width = min(geo.size.width, geo.size.height * 2.1)
            let height = width / 2.1
            let cap = width * 0.07, body = width - cap - width * 0.03
            let line = max(1, height * 0.1), inset = line + height * 0.08
            let low = !charging && level <= 0.2
            let fill: AnyShapeStyle = charging ? AnyShapeStyle(Theme.done) : low ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.foreground)
            HStack(spacing: width * 0.03) {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: height * 0.3, style: .continuous)
                        .strokeBorder(Color(white: 0.55), lineWidth: line)
                    RoundedRectangle(cornerRadius: height * 0.16, style: .continuous)
                        .fill(fill)
                        .frame(width: max(height * 0.2, (body - inset * 2) * min(max(level, 0), 1)))
                        .padding(inset)
                    if charging {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: height * 0.62, weight: .bold))
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.5), radius: 0.5)
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(width: body, height: height)
                Capsule().fill(Color(white: 0.55)).frame(width: cap, height: height * 0.36)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

enum Theme {
    static let accent = Color(red: 1.0, green: 0.31, blue: 0.16)
    static let ink = Color(white: 0.92)
    static let muted = Color(white: 0.5)
    static let dim = Color(white: 0.2)
    // Agent session states: orange (the accent) running, yellow needs you, emerald done, pink-red stopped.
    // Yellow and pink-red sit far enough either side of the orange to tell apart at a glance.
    static let attention = Color(red: 1.0, green: 0.85, blue: 0.22)
    static let done = Color(red: 0.16, green: 0.68, blue: 0.42)
    static let failed = Color(red: 1.0, green: 0.3, blue: 0.52)
    /// Claude's own clay orange, for its mark.
    static let claude = Color(red: 0.85, green: 0.47, blue: 0.34)

    /// Big numbers, like the timer and limits: light and rounded at size, with digits that don't jiggle as they count.
    static func display(_ size: CGFloat) -> Font {
        .system(size: size, weight: size >= 24 ? .light : .regular, design: .rounded).monospacedDigit()
    }
    static let label = Font.system(size: 8.5, weight: .medium, design: .monospaced)
    static let body = Font.system(size: 11, weight: .regular, design: .monospaced)
}

private func dot(_ center: CGPoint, _ radius: CGFloat) -> Path {
    Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
}

// MARK: - Dot graphics

/// Horizontal dot gauge; the leading edge of the fill is highlighted.
struct DotMeter: View {
    let fraction: Double
    var count = 24
    var rows = 1
    var alert = false
    /// Colors every lit dot, e.g. with the album art's color, in place of white with an orange tip.
    var tint: Color?

    var body: some View {
        Canvas { context, size in
            let width = size.width / CGFloat(count)
            let height = size.height / CGFloat(rows)
            let radius = min(width, height) * 0.32
            let lit = Int((min(max(fraction, 0), 1) * Double(count)).rounded())
            for column in 0..<count {
                let color: Color = column >= lit ? Theme.dim
                    : alert ? Theme.accent : tint ?? (column == lit - 1 ? Theme.accent : Theme.ink)
                for row in 0..<rows {
                    let center = CGPoint(x: (CGFloat(column) + 0.5) * width, y: (CGFloat(row) + 0.5) * height)
                    context.fill(dot(center, radius), with: .color(color))
                }
            }
        }
    }
}

/// Radial tick gauge with a dotted inner ring.
struct DotRing: View, Animatable {
    var fraction: Double
    var ticks = 48
    var tickLength: CGFloat = 6
    var innerDots = true
    /// A hand from the middle to the end of the lit ticks, in this color.
    var hand: Color?

    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let outer = min(size.width, size.height) / 2 - 1
            let lit = Int((min(max(fraction, 0), 1) * Double(ticks)).rounded())
            for tick in 0..<ticks {
                let angle = (Double(tick) / Double(ticks)) * 2 * .pi - .pi / 2
                let direction = CGPoint(x: cos(angle), y: sin(angle))
                var line = Path()
                line.move(to: CGPoint(x: center.x + direction.x * (outer - tickLength), y: center.y + direction.y * (outer - tickLength)))
                line.addLine(to: CGPoint(x: center.x + direction.x * outer, y: center.y + direction.y * outer))
                let color: Color = tick >= lit ? Theme.dim : (tick == lit - 1 ? Theme.accent : Theme.ink)
                context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))

                if innerDots, tick.isMultiple(of: 2) {
                    let inner = outer - 11
                    context.fill(dot(CGPoint(x: center.x + direction.x * inner, y: center.y + direction.y * inner), 0.7),
                                 with: .color(Theme.dim))
                }
            }
            if let hand {
                let angle = min(max(fraction, 0), 1) * 2 * .pi - .pi / 2
                let reach = outer - tickLength - 4
                var line = Path()
                line.move(to: center)
                line.addLine(to: CGPoint(x: center.x + cos(angle) * reach, y: center.y + sin(angle) * reach))
                context.stroke(line, with: .color(hand), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
                context.fill(dot(center, 2.6), with: .color(hand))
                context.fill(dot(center, 1), with: .color(.black))
            }
        }
    }
}

/// Concentric dotted "record".
struct DotDisc: View {
    var active: Bool

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = min(size.width, size.height) / 2
            for (ring, count) in [(1.0, 30), (0.74, 22), (0.5, 14)] {
                let color = active && ring == 1.0 ? Theme.ink : Theme.muted.opacity(ring == 1.0 ? 0.7 : 0.45)
                for i in 0..<count {
                    let angle = Double(i) / Double(count) * 2 * .pi
                    let r = radius * ring - 1
                    context.fill(dot(CGPoint(x: center.x + cos(angle) * r, y: center.y + sin(angle) * r), 0.8), with: .color(color))
                }
            }
            context.fill(dot(center, 3), with: .color(active ? Theme.accent : Theme.muted))
        }
    }
}

/// Album art as a grid of colored dots; brighter pixels get slightly larger dots.
struct DotArtwork: View {
    let art: DotArt
    var grid = 24
    @Environment(\.displayScale) private var scale

    var body: some View {
        Canvas { context, size in
            // A dot needs a few physical pixels to stay sharp, so non-Retina screens get a coarser grid,
            // and each cell spans whole pixels so the dots line up with the screen's pixel grid.
            let side = min(size.width, size.height) * scale
            let grid = max(1, min(grid, Int(side / 4)))
            let pixels = (side / CGFloat(grid)).rounded(.down)
            let pitch = pixels / scale
            let inset = ((side - pixels * CGFloat(grid)) / 2).rounded(.down) / scale
            for (index, color) in art.colors(grid).enumerated() {
                let center = CGPoint(x: inset + (CGFloat(index % grid) + 0.5) * pitch,
                                     y: inset + (CGFloat(index / grid) + 0.5) * pitch)
                let luma = 0.3 * color.x + 0.59 * color.y + 0.11 * color.z
                context.fill(dot(center, pitch * (0.26 + 0.16 * luma)), with: .color(Color(red: color.x, green: color.y, blue: color.z)))
            }
        }
    }
}

extension NowPlaying {
    /// The album art's color, or the accent when the art has none to give.
    var tint: Color { palette[0] }

    /// Two colors for the waveform's gradient: the art's main color and a contrasting one when it has both, else
    /// its one color running into a neighboring hue, so even single-color art gets a gradient. The accent stands in
    /// for art with no color at all.
    var palette: [Color] {
        let colors = artwork?.palette ?? []
        if colors.count > 1 { return colors.map { Color(red: $0.x, green: $0.y, blue: $0.z) } }
        let main = colors.first.map { NSColor(red: $0.x, green: $0.y, blue: $0.z, alpha: 1) } ?? NSColor(Theme.accent)
        guard let rgb = main.usingColorSpace(.deviceRGB) else { return [Color(main)] }
        let shifted = NSColor(hue: (rgb.hueComponent + 0.11).truncatingRemainder(dividingBy: 1),
                              saturation: rgb.saturationComponent * 0.9, brightness: min(1, rgb.brightnessComponent * 1.05), alpha: 1)
        return [Color(rgb), Color(shifted)]
    }
}

/// The current track's dotted artwork, or the dotted record when there is none.
struct NowPlayingArt: View {
    var grid = 24
    @Environment(NowPlaying.self) private var media

    var body: some View {
        if let art = media.artwork {
            DotArtwork(art: art, grid: grid)
        } else {
            DotDisc(active: media.isPlaying)
        }
    }
}

/// Thin capsule bars that swell up and down from their middle while music plays, like the Dynamic Island's
/// waveform, and rest as short pills when paused.
struct Waveform: View {
    let playing: Bool
    var bars = 5
    /// Blended left to right across the bars; one color fills them all.
    var colors: [Color] = [Theme.accent]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 24, paused: !playing || reduceMotion)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                let pitch = size.width / CGFloat(bars)
                let width = pitch * 0.5
                var path = Path()
                for bar in 0..<bars {
                    // Two out-of-step waves per bar, so the bars never move in lockstep; the middle ones reach highest.
                    let b = Double(bar)
                    let wave = abs(0.6 * sin(time * (5.1 + b * 1.3) + b) + 0.4 * sin(time * (3.7 - b * 0.6) + b * 2))
                    let middle = Double(bars - 1) / 2
                    let reach = 1 - 0.35 * abs(b - middle) / max(middle, 1)
                    let level = playing && !reduceMotion ? wave * reach : 0
                    let height = max(width, size.height * (0.2 + 0.8 * level))
                    let rect = CGRect(x: (CGFloat(bar) + 0.5) * pitch - width / 2, y: (size.height - height) / 2,
                                      width: width, height: height)
                    path.addPath(Capsule().path(in: rect))
                }
                let shading: GraphicsContext.Shading = !playing ? .color(Theme.muted)
                    : colors.count < 2 ? .color(colors.first ?? Theme.accent)
                    : .linearGradient(Gradient(colors: colors), startPoint: CGPoint(x: pitch / 2, y: 0),
                                      endPoint: CGPoint(x: size.width - pitch / 2, y: 0))
                context.fill(path, with: shading)
            }
        }
    }
}

/// A ring of dots with a bright one chasing around it, for "working".
struct DotSpinner: View {
    var color = Theme.accent
    var count = 8
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 10, paused: reduceMotion)) { timeline in
            let head = Int(timeline.date.timeIntervalSinceReferenceDate * 10) % count
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let radius = min(size.width, size.height) / 2
                for index in 0..<count {
                    let angle = Double(index) / Double(count) * 2 * .pi - .pi / 2
                    let point = CGPoint(x: center.x + cos(angle) * (radius - 1.5), y: center.y + sin(angle) * (radius - 1.5))
                    // The head is bright; the two behind it fade into the dimmed ring.
                    let behind = (head - index + count) % count
                    let fill = behind == 0 ? color : behind < 3 ? color.opacity(0.6 - Double(behind) * 0.2) : Theme.dim
                    context.fill(dot(point, radius * 0.16), with: .color(fill))
                }
            }
        }
    }
}

// MARK: - Formatting

enum Format {
    static func percent(_ fraction: Double) -> String {
        String(Int((fraction * 100).rounded()))
    }

    /// Track time, e.g. "3:07".
    static func clock(_ seconds: Double) -> String {
        let total = max(0, Int(seconds))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    /// A timer length for a chip: "45S", "5M", "1H", "1H30", or "1:30" when it isn't whole minutes.
    static func span(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        if total < 60 { return "\(total)s" }
        guard total % 60 == 0 else { return clock(seconds) }
        let minutes = total / 60
        if minutes < 60 { return "\(minutes)m" }
        return minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h\(minutes % 60)"
    }

    static func duration(_ interval: TimeInterval) -> String {
        let minutes = max(0, Int(interval / 60))
        switch minutes {
        case ..<60: return "\(minutes)m"
        case ..<1440: return "\(minutes / 60)h \(minutes % 60)m"
        default: return "\(minutes / 1440)d \(minutes / 60 % 24)h"
        }
    }
}
