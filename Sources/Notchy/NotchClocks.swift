import SwiftUI

/// The notch's timer tab, laid out like the iPhone's timer: a ring of dots emptying beside the countdown and its name,
/// large round buttons to start, pause and cancel, the recent lengths underneath, and the alarm on one line beside them.
struct NotchClocksPage: View {
    @Environment(Clocks.self) private var clocks

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 14) {
                ring
                VStack(alignment: .leading, spacing: 3) {
                    Text((clocks.label ?? "Timer").uppercased())
                        .font(Theme.label.weight(.bold))
                        .foregroundStyle(clocks.timerRunning ? Theme.accent : Theme.muted)
                        .lineLimit(1)
                    // Typing a length, and a name, only makes sense before the timer starts.
                    EditableClock(text: Format.clock(clocks.timerActive ? clocks.timeLeft.rounded(.up) : clocks.duration),
                                  field: .timer, editable: !clocks.timerActive, commit: clocks.setDuration,
                                  size: 26, width: 150, placeholder: "tea 3m",
                                  initial: clocks.label.map { "\($0) \(Format.span(clocks.duration))" })
                    Text(status)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                buttons
            }
            HStack(spacing: 5) {
                ForEach(clocks.recents.sorted { $0.seconds < $1.seconds }, id: \.self) { preset in
                    Chip(text: preset.title, selected: !clocks.timerActive && clocks.duration == preset.seconds && clocks.label == preset.label) {
                        clocks.choose(preset)
                    }
                    .disabled(clocks.timerActive)
                    .opacity(clocks.timerActive ? 0.35 : 1)
                }
                Spacer(minLength: 8)
                AlarmLine()
            }
        }
    }

    /// Full while it waits to start, then emptying as the time runs down.
    private var ring: some View {
        let fraction = clocks.timerActive ? clocks.timeLeft / max(clocks.duration, 1) : 1
        return ZStack {
            DotRing(fraction: fraction, ticks: 36, tickLength: 4, innerDots: false)
            Image(systemName: clocks.timerRunning ? "hourglass" : "timer")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(clocks.timerRunning ? Theme.accent : Theme.muted)
                .contentTransition(.symbolEffect(.replace))
        }
        .frame(width: 54, height: 54)
    }

    private var status: String {
        if clocks.timerRunning, let end = clocks.timerEnd {
            return "Ends " + end.formatted(date: .omitted, time: .shortened)
        }
        if clocks.timerActive { return "Paused" }
        return "Scroll to set · click to type"
    }

    @ViewBuilder private var buttons: some View {
        HStack(spacing: 10) {
            if clocks.timerActive {
                RoundButton(symbol: "xmark", tint: Theme.ink, help: "Cancel") { clocks.resetTimer() }
                RoundButton(symbol: clocks.timerRunning ? "pause.fill" : "play.fill", tint: Theme.accent,
                            help: clocks.timerRunning ? "Pause" : "Resume") {
                    clocks.timerRunning ? clocks.pauseTimer() : clocks.startTimer()
                }
            } else {
                RoundButton(symbol: "play.fill", tint: Theme.accent, help: "Start", action: clocks.startTimer)
            }
        }
    }
}

/// The daily alarm on one line: its time (click to type a new one), when it rings next, and a switch.
private struct AlarmLine: View {
    @Environment(Clocks.self) private var clocks

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "alarm")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(clocks.alarmOn ? Theme.ink : Theme.muted)
            EditableClock(text: clocks.alarmTime, field: .alarm, editable: clocks.ringing != .alarm, commit: clocks.setAlarm,
                          size: 13, width: 52)
                .opacity(clocks.alarmOn || clocks.editing == .alarm ? 1 : 0.4)
            if clocks.alarmOn, let next = clocks.alarmNext {
                TimelineView(.everyMinute) { context in
                    Text("IN " + Format.duration(next.timeIntervalSince(context.date) + 59).uppercased())
                        .font(Theme.label)
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                }
            }
            MiniSwitch(on: clocks.alarmOn) { clocks.alarmOn.toggle() }
                .help(clocks.alarmOn ? "Turn the alarm off" : "Turn the alarm on")
        }
    }
}

/// A small switch that fits on a line of text.
private struct MiniSwitch: View {
    let on: Bool
    let action: () -> Void

    var body: some View {
        Capsule()
            .fill(on ? Theme.done : Theme.dim)
            .frame(width: 24, height: 14)
            .overlay(alignment: on ? .trailing : .leading) {
                Circle().fill(Theme.ink).frame(width: 10, height: 10).padding(2)
            }
            .contentShape(Capsule())
            .onTapGesture {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.75)) { action() }
            }
    }
}

/// A large round button like the iPhone Clock app's: the symbol in its color on a soft disc of the same color.
private struct RoundButton: View {
    let symbol: String
    let tint: Color
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button {
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(tint)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 40, height: 40)
                .background(Circle().fill(tint.opacity(hovering ? 0.28 : 0.18)))
                .contentShape(Circle())
        }
        .buttonStyle(RoundPress())
        .onHover { hovering = $0 }
        .help(help)
    }
}

private struct RoundPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// A timer that finished or the alarm going off, as a card under the notch: a pulsing badge, what rang, and
/// +1 min, Repeat and Stop for a timer, or Snooze and Stop for the alarm.
struct RingingCard: View {
    let alarm: Bool
    @Environment(Clocks.self) private var clocks
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                if !reduceMotion {
                    Circle()
                        .stroke(Theme.accent, lineWidth: 1.5)
                        .scaleEffect(pulse ? 1.45 : 1)
                        .opacity(pulse ? 0 : 0.8)
                        .onAppear {
                            withAnimation(.easeOut(duration: 1.1).repeatForever(autoreverses: false)) { pulse = true }
                        }
                }
                Circle().fill(Theme.accent.opacity(0.18))
                Image(systemName: alarm ? "alarm.fill" : "timer")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.accent)
            }
            .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(alarm ? "Alarm" : "\(clocks.label ?? "Timer") done")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Text(alarm ? clocks.alarmTime : Format.clock(clocks.duration) + " is up")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.muted)
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                if alarm {
                    pill("Snooze", action: clocks.snooze)
                } else {
                    pill("+1 min") { clocks.extendTimer(60) }
                    pill("Repeat", action: clocks.repeatTimer)
                }
                pill("Stop", filled: true, action: alarm ? clocks.stop : clocks.resetTimer)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 4)
    }

    private func pill(_ title: String, filled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(filled ? .black : Theme.ink)
                .padding(.horizontal, 11)
                .frame(height: 24)
                .background(Capsule().fill(filled ? Theme.accent : .white.opacity(0.12)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
