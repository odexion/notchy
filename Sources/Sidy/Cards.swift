import SwiftUI

struct ModuleCard: View {
    let module: Module
    let index: Int
    @Environment(AIUsage.self) private var usage

    var body: some View {
        switch module {
        case .cpu: CPUCard(index: index)
        case .gpu: GPUCard(index: index)
        case .memory: MemoryCard(index: index)
        case .storage: StorageCard(index: index)
        case .network: NetworkCard(index: index)
        case .claude: LimitCard(index: index, title: "Claude", state: usage.claude)
        case .codex: LimitCard(index: index, title: "Codex", state: usage.codex)
        case .battery: BatteryCard(index: index)
        case .media: MediaCard(index: index)
        case .system: SystemCard(index: index)
        case .timer: TimerCard(index: index)
        case .alarm: AlarmCard(index: index)
        case .notes: NotesCard(index: index)
        }
    }
}

private struct CPUCard: View {
    let index: Int
    @Environment(SystemMonitor.self) private var system

    var body: some View {
        Card(index: index, title: "CPU Load", badge: Badge(text: "\(system.cores) cores", color: Theme.muted)) {
            BigValue(value: Format.percent(system.cpu), unit: "%")
            Spacer(minLength: 0)
            DotBars(values: system.cpuHistory).frame(height: 32)
        }
    }
}

private struct GPUCard: View {
    let index: Int
    @Environment(SystemMonitor.self) private var system

    var body: some View {
        let history = system.gpuHistory
        Card(index: index, title: "GPU") {
            HStack(spacing: 14) {
                ZStack {
                    DotRing(fraction: system.gpu)
                    Text(Format.percent(system.gpu) + "%").font(Theme.display(17)).foregroundStyle(Theme.ink)
                }
                .frame(width: 80, height: 80)
                VStack(alignment: .leading, spacing: 10) {
                    legend("Peak", history.max() ?? 0, Theme.accent)
                    legend("Avg", history.reduce(0, +) / Double(history.count), Theme.ink)
                }
            }
        }
    }

    private func legend(_ label: String, _ value: Double, _ color: Color) -> some View {
        HStack(alignment: .top, spacing: 5) {
            Circle().fill(color).frame(width: 4, height: 4).padding(.top, 3)
            Stat(label: label, value: Format.percent(value) + "%")
        }
    }
}

private struct MemoryCard: View {
    let index: Int
    @Environment(SystemMonitor.self) private var system

    var body: some View {
        let used = Double(system.memoryUsed)
        let total = Double(system.memoryTotal)
        let (value, unit) = Format.bytes(used, base: 1024)
        let fraction = used / total
        Card(index: index, title: "Memory", badge: Badge(text: Format.bytes(total, base: 1024).0 + " GB", color: Theme.muted)) {
            BigValue(value: value, unit: unit)
            Spacer(minLength: 0)
            DotMeter(fraction: fraction, alert: fraction > 0.9).frame(height: 7)
            Spacer(minLength: 0)
            HStack {
                Stat(label: "Used", value: Format.percent(fraction) + "%")
                Spacer()
                Stat(label: "Free", value: Format.size(max(total - used, 0), base: 1024), alignment: .trailing)
            }
        }
    }
}

private struct StorageCard: View {
    let index: Int
    @Environment(SystemMonitor.self) private var system

    var body: some View {
        let free = Double(system.diskFree)
        let total = Double(max(system.diskTotal, 1))
        let (value, unit) = Format.bytes(free)
        Card(index: index, title: "Storage", badge: Badge(text: "Macintosh HD", color: Theme.muted)) {
            BigValue(value: value, unit: unit + " free")
            Spacer(minLength: 0)
            DotMeter(fraction: 1 - free / total, alert: free / total < 0.1).frame(height: 7)
            Spacer(minLength: 0)
            HStack {
                Stat(label: "Used", value: Format.size(total - free))
                Spacer()
                Stat(label: "Total", value: Format.size(total), alignment: .trailing)
            }
        }
    }
}

private struct NetworkCard: View {
    let index: Int
    @Environment(SystemMonitor.self) private var system

    var body: some View {
        let peak = max((system.downloadHistory + system.uploadHistory).max() ?? 0, 50_000)
        Card(index: index, title: "Network") {
            HStack {
                Stat(label: "↓ Down", value: Format.rate(system.download))
                Spacer()
                Stat(label: "↑ Up", value: Format.rate(system.upload), alignment: .trailing)
            }
            Spacer(minLength: 0)
            DotSpark(series: [system.downloadHistory.map { $0 / peak }, system.uploadHistory.map { $0 / peak }])
                .frame(height: 44)
        }
    }
}

private struct LimitCard: View {
    let index: Int
    let title: String
    let state: LimitState

    var body: some View {
        let badge = state.error == nil ? Badge(text: state.plan ?? "Live") : Badge(text: "Stale", color: Theme.muted)
        Card(index: index, title: title, badge: badge) {
            if state.windows.isEmpty {
                Text(state.error ?? "Loading…").font(Theme.body).foregroundStyle(Theme.muted)
            } else {
                VStack(spacing: 12) {
                    ForEach(state.windows.prefix(2), id: \.label) { LimitRow(window: $0) }
                }
            }
        }
    }
}

/// "5H LEFT  ↺ 2h 10m  64%" over a dotted meter. Shared by the limit cards and the notch.
struct LimitRow: View {
    let window: LimitWindow
    var valueSize: CGFloat = 19

    var body: some View {
        let left = 1 - window.used
        VStack(spacing: 5) {
            HStack(alignment: .lastTextBaseline, spacing: 6) {
                Text("\(window.label) left".uppercased()).font(Theme.label).foregroundStyle(Theme.muted).fixedSize()
                Spacer(minLength: 0)
                if let reset = window.resetsAt {
                    Text("↺ " + Format.duration(reset.timeIntervalSinceNow))
                        .font(Theme.label).foregroundStyle(Theme.muted).fixedSize()
                }
                Text(Format.percent(left) + "%")
                    .font(Theme.display(valueSize))
                    .foregroundStyle(left < 0.2 ? Theme.accent : Theme.ink)
                    .fixedSize()
            }
            DotMeter(fraction: left, alert: left < 0.2).frame(height: 6)
        }
    }
}

private struct BatteryCard: View {
    let index: Int
    @Environment(SystemMonitor.self) private var system

    var body: some View {
        let battery = system.battery
        Card(index: index, title: "Battery", badge: battery?.charging == true ? Badge(text: "Charging") : nil) {
            if let battery {
                HStack(alignment: .center) {
                    BigValue(value: Format.percent(battery.level), unit: "%")
                    Spacer()
                    BatteryGlyph(level: battery.level).frame(width: 52, height: 22)
                }
                Spacer(minLength: 0)
                HStack {
                    Stat(label: "Source", value: battery.pluggedIn ? "Power adapter" : "Battery")
                    Spacer()
                    Stat(label: battery.charging ? "Until full" : "Remaining",
                         value: battery.minutesRemaining.map { Format.duration(Double($0) * 60) } ?? "—",
                         alignment: .trailing)
                }
            } else {
                BigValue(value: "AC", size: 30)
                Spacer(minLength: 0)
                Stat(label: "Source", value: "No battery")
            }
        }
    }
}

private struct MediaCard: View {
    let index: Int
    @Environment(NowPlaying.self) private var media

    var body: some View {
        let badge = media.source.map { Badge(text: $0, color: media.isPlaying ? Theme.accent : Theme.muted) }
        Card(index: index, title: "Now Playing", badge: badge) {
            HStack(spacing: 10) {
                NowPlayingArt(grid: 17).frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 4) {
                    Text(media.title ?? "Nothing playing").font(Theme.body).foregroundStyle(Theme.ink)
                    Text(media.artist ?? "Spotify · YT Music").font(Theme.label).foregroundStyle(Theme.muted)
                }
                .lineLimit(1)
            }
            Spacer(minLength: 0)
            SeekBar()
            MediaControls().padding(.top, 6)
        }
    }
}

/// Elapsed time, previous / play-pause / next, and the track length. Shared by the card and the notch.
struct MediaControls: View {
    @Environment(NowPlaying.self) private var media

    var body: some View {
        TimelineView(.animation(minimumInterval: 1, paused: !media.isPlaying)) { context in
            HStack(spacing: 0) {
                Text(media.duration == nil ? "" : Format.clock(media.position(at: context.date)))
                    .frame(width: 30, alignment: .leading)
                Spacer(minLength: 0)
                HStack(spacing: 12) {
                    control("backward.end.fill", size: 9, action: media.previous)
                    Button(action: media.playPause) {
                        Image(systemName: media.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(Theme.accent)
                            .frame(width: 26, height: 26)
                            .overlay(Circle().strokeBorder(Theme.accent, lineWidth: 1.2))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    control("forward.end.fill", size: 9, action: media.next)
                }
                Spacer(minLength: 0)
                Text(media.duration.map(Format.clock) ?? "")
                    .frame(width: 30, alignment: .trailing)
            }
            .font(Theme.label)
            .foregroundStyle(Theme.muted)
        }
        .disabled(media.source == nil)
        .opacity(media.source == nil ? 0.35 : 1)
    }

    private func control(_ symbol: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size)).foregroundStyle(Theme.ink).padding(4).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Dotted progress bar; click or drag anywhere on it to seek.
struct SeekBar: View {
    var tint: Color?
    @Environment(NowPlaying.self) private var media
    @State private var scrub: Double?

    var body: some View {
        GeometryReader { proxy in
            // Ticks only while playing: a paused track's position doesn't move.
            TimelineView(.animation(minimumInterval: 1, paused: !media.isPlaying)) { context in
                let progress = media.duration.map { media.position(at: context.date) / $0 } ?? 0
                DotMeter(fraction: scrub ?? progress, count: 30, alert: scrub != nil, tint: tint)
                    .frame(height: 6)
                    .frame(maxHeight: .infinity)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { scrub = min(max($0.location.x / proxy.size.width, 0), 1) }
                    .onEnded { _ in
                        if let scrub, let duration = media.duration { media.seek(to: scrub * duration) }
                        scrub = nil
                    }
            )
        }
        .frame(height: 14)
        .disabled(media.duration == nil)
    }
}

private struct SystemCard: View {
    let index: Int
    @Environment(SystemMonitor.self) private var system

    var body: some View {
        let level = system.thermal.rawValue
        Card(index: index, title: "System", badge: Badge(text: "Thermal", color: level >= 2 ? Theme.accent : Theme.muted)) {
            BigValue(value: system.thermal.name, size: 26)
            Spacer(minLength: 0)
            DotMeter(fraction: Double(level + 1) / 4, alert: level >= 2).frame(height: 6)
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                Stat(label: "Uptime", value: Format.duration(Date().timeIntervalSince(system.bootDate)))
                Spacer()
                Stat(label: "Load 1m", value: String(format: "%.2f", system.loadAverage[0]), alignment: .trailing)
            }
        }
    }
}

private struct TimerCard: View {
    let index: Int
    @Environment(Clocks.self) private var clocks

    var body: some View {
        Card(index: index, title: "Timer", badge: clocks.timerBadge) { TimerControls() }
    }
}

private struct AlarmCard: View {
    let index: Int
    @Environment(Clocks.self) private var clocks

    var body: some View {
        Card(index: index, title: "Alarm", badge: clocks.alarmBadge) { AlarmControls() }
    }
}

extension Clocks {
    var timerBadge: Badge? {
        ringing == .timer ? Badge(text: "Done")
            : timerRunning ? Badge(text: "Running")
            : timerActive ? Badge(text: "Paused", color: Theme.muted) : nil
    }

    var alarmBadge: Badge {
        ringing == .alarm ? Badge(text: "Ringing") : alarmOn ? Badge(text: "Daily") : Badge(text: "Off", color: Theme.muted)
    }
}

/// The countdown, its meter and presets or controls. Shared by the Timer card and the notch.
struct TimerControls: View {
    @Environment(Clocks.self) private var clocks

    var body: some View {
        let ringing = clocks.ringing == .timer
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                if ringing {
                    BigValue(value: "DONE", size: 30)
                } else {
                    // Typing a length only makes sense before the timer starts.
                    EditableClock(text: Format.clock(clocks.timerActive ? clocks.timeLeft.rounded(.up) : clocks.duration),
                                  field: .timer, editable: !clocks.timerActive, commit: clocks.setDuration)
                }
                Spacer(minLength: 4)
                if !clocks.timerActive && !ringing {
                    VStack(spacing: 2) {
                        ClockButton(symbol: "plus") { clocks.addTime(60) }
                        ClockButton(symbol: "minus") { clocks.duration = max(clocks.duration - 60, 60) }
                    }
                }
            }
            Spacer(minLength: 0)
            DotMeter(fraction: ringing ? 1 : clocks.timerActive ? clocks.timeLeft / max(clocks.duration, 1) : 0, alert: ringing)
                .frame(height: 6)
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                if ringing {
                    Spacer()
                    StopButton(action: clocks.resetTimer)
                } else if clocks.timerActive {
                    Chip(text: "+1M") { clocks.addTime(60) }
                    Spacer()
                    ClockButton(symbol: "arrow.counterclockwise", action: clocks.resetTimer)
                    PlayButton(playing: clocks.timerRunning) { clocks.timerRunning ? clocks.pauseTimer() : clocks.startTimer() }
                } else {
                    // The recent lengths, shortest first so the chips keep their places.
                    ForEach(clocks.recents.sorted { $0.seconds < $1.seconds }.prefix(3), id: \.self) { preset in
                        Chip(text: Format.span(preset.seconds), selected: clocks.duration == preset.seconds && clocks.label == preset.label) {
                            clocks.choose(preset)
                        }
                        .help(preset.label ?? "")
                    }
                    Spacer(minLength: 0)
                    PlayButton(playing: false, action: clocks.startTimer)
                }
            }
        }
    }
}

/// The alarm time with its steppers, and snooze or the countdown to the next ring. Shared by the Alarm card and the notch.
struct AlarmControls: View {
    @Environment(Clocks.self) private var clocks

    var body: some View {
        @Bindable var clocks = clocks
        let ringing = clocks.ringing == .alarm
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 8) {
                stepper(hours: 1)
                EditableClock(text: clocks.alarmTime, field: .alarm, editable: !ringing, commit: clocks.setAlarm)
                    .opacity(clocks.alarmOn || ringing || clocks.editing == .alarm ? 1 : 0.4)
                stepper(minutes: 5)
                Spacer(minLength: 0)
            }
            Spacer(minLength: 0)
            HStack(alignment: .center) {
                if ringing {
                    Chip(text: "Snooze 5M", action: clocks.snooze)
                    Spacer()
                    StopButton(action: clocks.stop)
                } else {
                    Stat(label: "Rings in", value: clocks.alarmNext.map { Format.duration($0.timeIntervalSince(clocks.now) + 59) } ?? "—")
                    Spacer()
                    Toggle("", isOn: $clocks.alarmOn).toggleStyle(DotToggleStyle())
                }
            }
        }
    }

    /// Up and down arrows beside the time; hours on the left, minutes (in fives) on the right.
    private func stepper(hours: Int = 0, minutes: Int = 0) -> some View {
        VStack(spacing: 2) {
            ClockButton(symbol: "chevron.up") { clocks.stepAlarm(hours: hours, minutes: minutes) }
            ClockButton(symbol: "chevron.down") { clocks.stepAlarm(hours: -hours, minutes: -minutes) }
        }
    }
}

/// The time in the display font; click it to type a new one. Enter or clicking away saves, Esc cancels,
/// and text that isn't a time leaves the old one.
struct EditableClock: View {
    let text: String
    let field: Clocks.Field
    let editable: Bool
    let commit: (String) -> Bool
    /// The digits' height, and how wide the field is while typing.
    var size: CGFloat = 30
    var width: CGFloat = 88
    var placeholder = ""
    /// What the field starts with while typing, if not the time shown.
    var initial: String?
    @Environment(Clocks.self) private var clocks
    @State private var draft = ""
    @State private var done = false
    @FocusState private var focused: Bool

    var body: some View {
        if clocks.editing == field {
            TextField(placeholder, text: $draft)
                .textFieldStyle(.plain)
                .font(Theme.display(size))
                .foregroundStyle(Theme.accent)
                .tint(Theme.accent)
                .frame(width: width)
                .focused($focused)
                .onAppear {
                    draft = initial ?? text
                    done = false
                    focused = true
                }
                .onSubmit { finish(save: true) }
                .onExitCommand { finish(save: false) }
                .onChange(of: focused) { _, focused in if !focused { finish(save: true) } }
                // Editing can also end from outside, e.g. clicking another app; keep what was typed.
                .onDisappear { if !done { _ = commit(draft) } }
        } else {
            DotClock(text: text, size: size)
                .contentShape(Rectangle())
                .onTapGesture {
                    guard editable else { return }
                    // A click on the time isn't a click in a text field, so the panel wouldn't take the keyboard
                    // on its own and the typing would go to the app in front.
                    Self.panelUnderPointer()?.makeKey()
                    clocks.editing = field
                }
                .help(editable ? "Click to type a time" : "")
        }
    }

    /// Sidy's frontmost window under the pointer: the notch or the sidebar.
    private static func panelUnderPointer() -> NSWindow? {
        let point = NSEvent.mouseLocation
        return NSApp.windows
            .filter { $0.isVisible && $0.canBecomeKey && $0.frame.contains(point) }
            .max { $0.level.rawValue < $1.level.rawValue }
    }

    private func finish(save: Bool) {
        guard !done else { return }
        done = true
        if save, draft != text { _ = commit(draft) }
        if clocks.editing == field { clocks.editing = nil }
    }
}

/// A time in the display font. Doto's own colon is cluttered, so it is drawn as two plain dots.
struct DotClock: View {
    let text: String
    var size: CGFloat = 30

    var body: some View {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        HStack(spacing: size * 0.08) {
            ForEach(Array(parts.enumerated()), id: \.offset) { index, part in
                if index > 0 {
                    VStack(spacing: size * 0.2) {
                        ForEach(0..<2, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 1).fill(Theme.ink).frame(width: size * 0.1, height: size * 0.1)
                        }
                    }
                }
                Text(part).font(Theme.display(size)).foregroundStyle(Theme.ink)
            }
        }
        .lineLimit(1)
        .fixedSize()
    }
}

struct ClockButton: View {
    let symbol: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(hovering ? Theme.accent : Theme.ink)
                .frame(width: 20, height: 16)
                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(.white.opacity(hovering ? 0.1 : 0.05)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

struct Chip: View {
    let text: String
    var selected = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(text.uppercased())
                .font(Theme.label)
                .foregroundStyle(selected ? Theme.accent : Theme.ink)
                .padding(.horizontal, 5)
                .frame(height: 18)
                .background(Capsule().fill(.white.opacity(selected ? 0.1 : 0.05)))
                .overlay(Capsule().strokeBorder(Theme.accent.opacity(selected ? 0.7 : 0), lineWidth: 0.8))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
    }
}

private struct PlayButton: View {
    let playing: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: playing ? "pause.fill" : "play.fill")
                .font(.system(size: 9))
                .foregroundStyle(Theme.accent)
                .frame(width: 26, height: 26)
                .overlay(Circle().strokeBorder(Theme.accent, lineWidth: 1.2))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }
}

struct StopButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("STOP")
                .font(Theme.label.weight(.bold))
                .foregroundStyle(.black)
                .padding(.horizontal, 14)
                .frame(height: 24)
                .background(Capsule().fill(Theme.accent))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

extension ProcessInfo.ThermalState {
    var name: String {
        switch self {
        case .nominal: "COOL"
        case .fair: "WARM"
        case .serious: "HOT"
        case .critical: "CRITICAL"
        @unknown default: "—"
        }
    }
}
