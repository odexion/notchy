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

    static func display(_ size: CGFloat) -> Font { .custom("Doto", size: size).weight(.black) }
    static let label = Font.system(size: 8.5, weight: .medium, design: .monospaced)
    static let body = Font.system(size: 11, weight: .regular, design: .monospaced)
}

private func dot(_ center: CGPoint, _ radius: CGFloat) -> Path {
    Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
}

// MARK: - Card

struct Badge {
    var text: String
    var color: Color = Theme.accent
}

extension EnvironmentValues {
    /// Liquid glass in place of the dark fills, when turned on in Settings. Only the sidebar sets it.
    @Entry var glass = false
}

/// Liquid glass needs macOS 26; earlier systems keep the dark look whatever the setting says.
var glassAvailable: Bool {
    if #available(macOS 26, *) { true } else { false }
}

extension View {
    /// A sidebar surface in `shape`: liquid glass when `glass` is on, otherwise `solid`.
    @ViewBuilder
    func surface(_ shape: some Shape, glass: Bool, @ViewBuilder solid: () -> some View) -> some View {
        if glass, #available(macOS 26, *) {
            // Dark glass, so the light ink stays readable over a bright desktop.
            self.glassEffect(.regular.tint(.black.opacity(0.25)), in: shape)
                .environment(\.colorScheme, .dark)
        } else {
            self.background(solid())
        }
    }
}

struct Card<Content: View>: View {
    static var size: CGSize { CGSize(width: 184, height: 128) }

    let index: Int
    let title: String
    var badge: Badge?
    @ViewBuilder var content: Content
    @Environment(\.glass) private var glass

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text(String(format: "%02d", index)).foregroundStyle(Theme.ink)
                Text(title.uppercased()).foregroundStyle(Theme.muted)
                Spacer(minLength: 4)
                if let badge {
                    Circle().fill(badge.color).frame(width: 4, height: 4)
                    Text(badge.text.uppercased()).foregroundStyle(badge.color)
                }
            }
            .font(Theme.label)
            .lineLimit(1)
            .padding(.bottom, 10)

            VStack(alignment: .leading, spacing: 0) { content }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(12)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .surface(RoundedRectangle(cornerRadius: 14, style: .continuous), glass: glass) {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(LinearGradient(colors: [Color(white: 0.145), Color(white: 0.095)], startPoint: .top, endPoint: .bottom))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [.white.opacity(0.12), .white.opacity(0.03)], startPoint: .top, endPoint: .bottom), lineWidth: 0.6)
                )
                .shadow(color: .black.opacity(0.45), radius: 10, y: 6)
        }
    }
}

/// A small caption over a value, like "UPTIME / 3d 4h".
struct Stat: View {
    let label: String
    let value: String
    var alignment: HorizontalAlignment = .leading

    var body: some View {
        VStack(alignment: alignment, spacing: 3) {
            Text(label.uppercased()).font(Theme.label).foregroundStyle(Theme.muted)
            Text(value).font(Theme.body).foregroundStyle(Theme.ink)
        }
        .lineLimit(1)
    }
}

/// Large dot-matrix number with a small unit, e.g. "42 %".
struct BigValue: View {
    let value: String
    var unit: String = ""
    var size: CGFloat = 34

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value).font(Theme.display(size)).foregroundStyle(Theme.ink)
            if !unit.isEmpty {
                Text(unit).font(Theme.label).foregroundStyle(Theme.muted)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}

// MARK: - Dot graphics

/// Column-of-dots history chart; the newest column is highlighted.
struct DotBars: View {
    let values: [Double]
    var rows = 7

    var body: some View {
        Canvas { context, size in
            let width = size.width / CGFloat(values.count)
            let height = size.height / CGFloat(rows)
            let radius = min(width, height) * 0.3
            for (column, value) in values.enumerated() {
                let lit = value > 0.005 ? max(1, Int((value * Double(rows)).rounded())) : 0
                let color = column == values.count - 1 ? Theme.accent : Theme.ink
                for row in 0..<rows {
                    let center = CGPoint(x: (CGFloat(column) + 0.5) * width, y: size.height - (CGFloat(row) + 0.5) * height)
                    context.fill(dot(center, radius), with: .color(row < lit ? color : Theme.dim))
                }
            }
        }
    }
}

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
        }
    }
}

/// Dotted line chart for one or more normalized (0...1) series; the first series gets an end marker.
struct DotSpark: View {
    let series: [[Double]]
    var colors: [Color] = [Theme.ink, Theme.accent.opacity(0.75)]

    var body: some View {
        Canvas { context, size in
            let inset: CGFloat = 5
            for (index, values) in series.enumerated().reversed() where values.count > 1 {
                let points = values.enumerated().map { i, v in
                    CGPoint(x: CGFloat(i) / CGFloat(values.count - 1) * (size.width - inset * 2) + inset,
                            y: inset + (1 - CGFloat(min(max(v, 0), 1))) * (size.height - inset * 2))
                }
                let color = colors[index % colors.count]
                for (a, b) in zip(points, points.dropFirst()) {
                    let steps = max(1, Int(hypot(b.x - a.x, b.y - a.y) / 3.2))
                    for step in 0..<steps {
                        let t = CGFloat(step) / CGFloat(steps)
                        context.fill(dot(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t), 0.85), with: .color(color))
                    }
                }
                if index == 0, let last = points.last {
                    context.fill(dot(last, 2.4), with: .color(Theme.accent))
                    context.stroke(dot(last, 4.5), with: .color(Theme.accent.opacity(0.5)), lineWidth: 0.7)
                }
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

    /// One or two colors from the album art, or the accent when the art has none to give.
    var palette: [Color] {
        let colors = (artwork?.palette ?? []).map { Color(red: $0.x, green: $0.y, blue: $0.z) }
        return colors.isEmpty ? [Theme.accent] : colors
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

struct BatteryGlyph: View {
    let level: Double

    var body: some View {
        HStack(spacing: 1.5) {
            DotMeter(fraction: level, count: 8, rows: 2, alert: level < 0.2)
                .padding(.horizontal, 4)
                .padding(.vertical, 3)
                .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Theme.muted, lineWidth: 1))
            RoundedRectangle(cornerRadius: 1).fill(Theme.muted).frame(width: 2, height: 7)
        }
    }
}

// MARK: - Formatting

enum Format {
    static func percent(_ fraction: Double) -> String {
        String(Int((fraction * 100).rounded()))
    }

    /// Returns a compact number and its unit, e.g. ("12.4", "GB").
    static func bytes(_ value: Double, base: Double = 1000) -> (String, String) {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var value = value
        var unit = 0
        while value >= base * 0.995, unit < units.count - 1 {
            value /= base
            unit += 1
        }
        let text = value < 10 && unit > 0 ? String(format: "%.1f", value) : String(Int(value.rounded()))
        return (text, units[unit])
    }

    static func size(_ value: Double, base: Double = 1000) -> String {
        let (number, unit) = bytes(value, base: base)
        return "\(number) \(unit)"
    }

    /// Tile-sized byte counts, e.g. "14G" or "7.2K".
    static func compact(_ value: Double, base: Double = 1000) -> String {
        let (number, unit) = bytes(value, base: base)
        return number + unit.prefix(1)
    }

    static func rate(_ bytesPerSecond: Double) -> String {
        let (value, unit) = bytes(bytesPerSecond)
        return "\(value) \(unit)/s"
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
