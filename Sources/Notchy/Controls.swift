import AppKit
import SwiftUI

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

    /// Notchy's frontmost window under the pointer: the notch or Settings.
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
