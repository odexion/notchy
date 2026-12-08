import AppKit
import SwiftUI

// MARK: - View

/// A short note that peeks out under the notch: a charger plugged in, an agent finishing its reply.
struct NotchMessage {
    var icon: Icon
    var title: String
    var detail: String
    /// A second, quieter line, like the start of the agent's reply.
    var body: String?
    var alert = false
    /// Overrides the alert color, e.g. green for a finished agent.
    var tint: Color?
    /// The tab hovering opens on while the note shows and for a little while after.
    var tab: NotchView.Tab = .music
    /// What clicking the notch does while the note shows.
    var action: (() -> Void)?
    /// The agent session a finished reply or a request for attention comes from; it gets a fuller card.
    var session: AgentSession?
    /// A device, network, drive or display change, shown as a card like the agents'.
    var device = false
    /// A button on a device card, like Eject for a drive.
    var button: (title: String, action: () -> Void)?
    /// A dot meter on a device card, like how much of an AI limit is left.
    var meter: Double?

    var isBattery: Bool { if case .battery = icon { true } else { false } }
}

/// Music in the notch. Closed it hugs the camera housing, widening for the track, a running timer or a working agent.
/// New tracks, alerts and finished agent replies peek out underneath, a ringing timer or alarm drops down with Stop,
/// and hovering (or clicking) opens a full player, with tabs for the timer and alarm and for agent sessions.
struct NotchView: View {
    enum Phase { case closed, peek, open }
    enum Tab { case music, clocks, ai }
    private enum Look { case closed, peek, ringing, open }

    /// Room around the open notch for its shadow.
    static let margin: CGFloat = 30
    private static let peekHeight: CGFloat = 26
    /// A peek with a second line.
    private static let peekTallHeight: CGFloat = 42
    private static let ringHeight: CGFloat = 58
    /// An agent's card under the notch.
    private static let agentHeight: CGFloat = 66
    /// A device's card under the notch.
    private static let deviceHeight: CGFloat = 50
    /// Keeps the ears' contents clear of the shoulders and bottom corners.
    private static let earInset: CGFloat = 14
    /// Space between the open notch's straight sides and its contents, so nothing crowds the bottom curves.
    private static let openInset: CGFloat = 32
    /// Springy on the way out, like the Dynamic Island, and nearly settled on the way back so it tucks
    /// into the notch with only a hint of bounce.
    private static let opening = Animation.spring(response: 0.4, dampingFraction: 0.74)
    private static let closing = Animation.spring(response: 0.36, dampingFraction: 0.9)
    /// Space between the header row and the tab's contents.
    private static let musicTop: CGFloat = 8
    /// The album art on the open music tab; the closed notch's art grows into it.
    private static let artSide: CGFloat = 52
    /// How long an agent's card stays after the pointer leaves it.
    private static let cardLinger: TimeInterval = 2.5
    /// How long after a note goes away hovering still opens on its tab.
    private static let noteLinger: TimeInterval = 12

    /// `tall` gives the timer and alarm controls the extra room they need.
    static func openSize(_ notch: CGSize, tall: Bool = false) -> CGSize {
        CGSize(width: max(440, notch.width + 240), height: notch.height + (tall ? 126 : 112))
    }

    static func windowSize(_ notch: CGSize) -> CGSize {
        let open = openSize(notch, tall: true)
        return CGSize(width: open.width + margin * 2, height: open.height + margin)
    }

    let notch: CGSize
    let events: NotchEvents
    var openSettings: () -> Void = {}
    @Environment(NowPlaying.self) private var media
    @Environment(Preferences.self) private var prefs
    @Environment(Clocks.self) private var clocks
    @Environment(AIUsage.self) private var usage
    @Environment(Agents.self) private var agents
    @Environment(DeviceEvents.self) private var devices
    @Environment(Updater.self) private var updater
    @State private var phase: Phase
    @State private var tab: Tab
    @State private var message: NotchMessage?
    /// The tab of the latest note, and until when opening the notch goes to it.
    @State private var noteTab: (tab: Tab, until: Date)?
    @State private var volume: Float?
    @State private var hoverWork: DispatchWorkItem?
    @Namespace private var tabSpace
    @State private var peekWork: DispatchWorkItem?
    @State private var volumeWork: DispatchWorkItem?
    @State private var inside = false
    @State private var swipe = CGSize.zero
    @State private var swiped = false
    @State private var dialed: CGFloat = 0

    /// `phase`, `tab` and `message` set where it starts, for renders of its states.
    init(notch: CGSize, events: NotchEvents = NotchEvents(), openSettings: @escaping () -> Void = {},
         phase: Phase = .closed, tab: Tab = .music, message: NotchMessage? = nil) {
        self.notch = notch
        self.events = events
        self.openSettings = openSettings
        _phase = State(initialValue: phase)
        _tab = State(initialValue: tab)
        _message = State(initialValue: message)
    }

    var body: some View {
        let size = self.size
        let shape = self.shape
        ZStack(alignment: .top) {
            switch look {
            case .open: expanded.transition(.notchContent)
            case .ringing: ringingPanel.transition(.notchContent)
            case .closed, .peek: compact.transition(.notchContent)
            }
            // One art view for every state, so it slides and grows between the ear and the open player
            // instead of fading out in one place and in at another.
            if let art = artPlacement {
                NowPlayingArt(grid: 40)
                    .frame(width: art.side, height: art.side)
                    .clipShape(RoundedRectangle(cornerRadius: art.side * 0.22, style: .continuous))
                    .position(art.center)
                    .transition(.opacity.combined(with: .scale(scale: 0.6)))
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .background(.black)
        .clipShape(shape)
        .shadow(color: .black.opacity(look == .open || look == .ringing ? 0.55 : 0), radius: 14, y: 6)
        .contentShape(shape)
        .onHover(perform: hover)
        .onTapGesture(perform: click)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(look == .open ? Self.opening : Self.closing, value: look)
        .animation(Self.closing, value: ear)
        .modifier(NotchAlerts(show: { peek($0) }))
        .onChange(of: media.title) { _, title in
            if title != nil, prefs.has(.trackPeek) { peek() }
        }
        .onChange(of: agents.announcement) { _, announcement in
            guard let session = announcement.flatMap({ agents.session($0.session) }), prefs.has(session.agent.feature) else { return }
            peek(message(for: session), for: Self.cardDuration(session.state))
        }
        .onChange(of: devices.latest?.id) { _, _ in
            if let event = devices.latest { show(event) }
        }
        // A new version drops down once, with a button to restart into it; the dot on the gear stays until then.
        .onChange(of: updater.state) { _, state in
            guard case .available(let version) = state else { return }
            peek(NotchMessage(icon: .symbol("arrow.down.circle.fill"), title: "Notchy \(version) is ready",
                              detail: "Restart to update", device: true, button: ("Restart", updater.install)), for: 8)
        }
        // Stopping a ringing timer or alarm leaves hovering on its tab for a while.
        .onChange(of: ringing) { _, ringing in
            // A timer or alarm going off taps, felt if a finger is on the trackpad.
            if ringing != nil { alertTap(.levelChange) }
            noteTab = (.clocks, Date() + Self.noteLinger)
        }
        .onAppear {
            // A display coming or going rebuilds the notch's panels; a change that arrived just then still shows.
            if let event = devices.latest, -event.date.timeIntervalSinceNow < 3 { show(event) }
            events.scroll = scroll
            // Clicking away from a time being typed ends the typing, which lets the notch close.
            events.resigned = { if clocks.editing != nil { clocks.editing = nil } }
        }
        // Typing held the notch open; once it ends, close if the pointer has already left.
        .onChange(of: clocks.editing) { _, editing in
            if editing == nil, !inside, phase == .open { hover(false) }
        }
    }

    // MARK: State

    /// A track is loaded, playing or paused.
    private var playing: Bool { media.title != nil }
    private var timing: Bool { prefs.has(.countdown) && clocks.timerActive }
    private var ringing: Clocks.Ringing? { prefs.has(.ringing) ? clocks.ringing : nil }
    /// An agent is busy and nothing else needs the closed notch's sides.
    private var agentWorking: AgentSession? {
        guard let session = agents.working, prefs.has(session.agent.feature) else { return nil }
        return session
    }
    /// The agent session whose card is peeking out, if any.
    private var agentPeek: AgentSession? { phase == .peek ? message?.session : nil }
    /// The device change whose card is peeking out, if any.
    private var devicePeek: NotchMessage? { phase == .peek && message?.device == true ? message : nil }
    /// An agent's or a device's card is out; it has the notch to itself and stays while the pointer is on it.
    private var cardPeek: Bool { agentPeek != nil || devicePeek != nil }
    /// The AI tab has more sessions than its three rows show, so two-finger scrolls belong to its list.
    private var agentsScroll: Bool { phase == .open && page == .ai && agents.sessions.count > 3 }

    /// The player, the timer controls and the session tiles need a little more height than the AI limits.
    private var tallPage: Bool { page == .music || page == .clocks || (page == .ai && !agents.sessions.isEmpty) }

    /// The open notch's tab, falling back to music when a tab's feature is off.
    private var page: Tab {
        switch tab {
        case .clocks where prefs.has(.clocks): .clocks
        case .ai where prefs.has(.usageTab): .ai
        default: .music
        }
    }

    private var look: Look {
        if ringing != nil { return .ringing }
        switch phase {
        case .closed: return .closed
        case .peek: return .peek
        case .open: return .open
        }
    }

    /// Width of each side of the closed notch, the same for music and a countdown so it never grows past that.
    private var ear: CGFloat { playing || timing || agentWorking != nil || devices.capsLock ? notch.height + 12 : 0 }
    /// Art, timer ring and equalizer size, so they fit menu-bar-high stand-ins too.
    private var glyph: CGFloat { min(20, notch.height - 10) }

    private var size: CGSize {
        let compact = CGSize(width: notch.width + ear * 2, height: notch.height)
        let roomy = max(compact.width, notch.width + 2 * (notch.height + 12)) + 60
        switch look {
        case .open: return Self.openSize(notch, tall: tallPage)
        case .ringing: return CGSize(width: max(roomy, ringing == .alarm ? 380 : 440), height: notch.height + Self.ringHeight)
        case .peek where agentPeek != nil:
            return CGSize(width: max(roomy, 410), height: notch.height + Self.agentHeight)
        case .peek where devicePeek != nil:
            return CGSize(width: max(roomy, 340), height: notch.height + Self.deviceHeight)
        case .peek:
            let tall = message?.body != nil
            return CGSize(width: roomy + (tall ? 40 : 0), height: notch.height + (tall ? Self.peekTallHeight : Self.peekHeight))
        case .closed: return compact
        }
    }

    /// Where the album art sits: in the left ear while closed, peeking or ringing, and at the top left
    /// of the open music tab. Nil while nothing plays or another tab is open.
    private var artPlacement: (center: CGPoint, side: CGFloat)? {
        guard playing, !cardPeek else { return nil }
        switch look {
        case .closed, .peek, .ringing:
            return (CGPoint(x: Self.earInset + glyph / 2, y: notch.height / 2), glyph)
        case .open:
            guard page == .music else { return nil }
            return (CGPoint(x: Self.openInset + Self.artSide / 2, y: notch.height + Self.musicTop + Self.artSide / 2), Self.artSide)
        }
    }

    private var shape: NotchShape {
        switch look {
        case .open: NotchShape(top: 16, bottom: 26)
        case .ringing: NotchShape(top: 8, bottom: 18)
        case .peek: NotchShape(top: 8, bottom: agentPeek != nil ? 24 : devicePeek != nil ? 22 : 16)
        case .closed: NotchShape(top: 6, bottom: notch.height * 0.4)
        }
    }

    // MARK: Closed and peeking

    private var compact: some View {
        VStack(spacing: 0) {
            ears
            if let session = agentPeek {
                AgentAlert(session: session).frame(height: Self.agentHeight).transition(.notchContent)
            } else if let device = devicePeek {
                DeviceAlert(message: device) { phase = .closed }.frame(height: Self.deviceHeight).transition(.notchContent)
            } else if phase == .peek {
                peekLine.transition(.notchContent)
            }
        }
        .frame(width: size.width)
    }

    /// Art (or the timer's ring) left of the camera; the countdown, a Caps Lock light or the waveform right of it.
    private var ears: some View {
        HStack(spacing: 0) {
            Group {
                if playing {
                    Color.clear  // The floating art sits here.
                } else if timing {
                    DotRing(fraction: clocks.timeLeft / max(clocks.duration, 1), ticks: 24, tickLength: 3, innerDots: false)
                } else if let agent = agentWorking?.agent {
                    IconView(icon: agent.icon).padding(3).foregroundStyle(Theme.ink)
                }
            }
            .frame(width: glyph, height: glyph)
            .opacity(cardPeek ? 0 : 1)  // A card has the stage to itself.
            .transition(.notchContent)
            .padding(.leading, Self.earInset)
            .frame(width: max(ear, 1), alignment: .leading)

            Spacer(minLength: notch.width)

            Group {
                if timing {
                    // Inset like the art; a long time spills toward the camera housing, which is black anyway.
                    Text(Format.clock(clocks.timeLeft.rounded(.up)))
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(clocks.timerRunning ? Theme.accent : Theme.muted)
                        .fixedSize()
                        .padding(.trailing, Self.earInset)
                } else if devices.capsLock {
                    Image(systemName: "capslock.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.done)
                        .padding(.trailing, Self.earInset)
                        .help("Caps Lock is on")
                } else if playing {
                    Waveform(playing: media.isPlaying, bars: 6, colors: media.palette).frame(width: 20, height: min(16, glyph - 4))
                        .padding(.trailing, Self.earInset)
                } else if agentWorking != nil {
                    DotSpinner(color: Theme.accent).frame(width: glyph - 2, height: glyph - 2).padding(.trailing, Self.earInset)
                }
            }
            .opacity(cardPeek ? 0 : 1)
            .transition(.notchContent)
            .frame(width: max(ear, 1), alignment: .trailing)
        }
        .frame(height: notch.height)
    }

    private var peekLine: some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                if let message {
                    let color = message.tint ?? (message.alert ? Theme.accent : Theme.ink)
                    IconView(icon: message.icon).frame(width: 11, height: 11).foregroundStyle(color)
                    Text(message.title).font(Theme.body).foregroundStyle(color).layoutPriority(1)
                    Text(message.detail).font(Theme.label).foregroundStyle(Theme.muted)
                } else {
                    Text(media.title ?? "").font(Theme.body).foregroundStyle(Theme.ink).layoutPriority(1)
                    Text(media.artist ?? "").font(Theme.label).foregroundStyle(Theme.muted)
                }
            }
            if let body = message?.body {
                Text(body).font(Theme.label).foregroundStyle(Theme.muted)
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 20)
        .frame(height: (message?.body == nil ? Self.peekHeight : Self.peekTallHeight) - 4)
    }

    // MARK: Ringing

    private var ringingPanel: some View {
        VStack(spacing: 0) {
            ears
            RingingCard(alarm: ringing == .alarm)
                .frame(height: Self.ringHeight - 4)
        }
        .frame(width: size.width)
    }

    // MARK: Open

    private var expanded: some View {
        let open = Self.openSize(notch, tall: tallPage)
        return VStack(spacing: 0) {
            header.frame(height: notch.height)
            Group {
                switch page {
                case .music: musicPage
                case .clocks: clocksPage
                case .ai: aiPage
                }
            }
            .padding(.top, Self.musicTop)
            .padding(.bottom, 16)
        }
        .padding(.horizontal, Self.openInset)
        .frame(width: open.width, height: open.height, alignment: .top)
    }

    /// The row beside the camera: tabs (or a title) on the left, and on the right the volume, the source,
    /// or what the tab is showing.
    private var header: some View {
        HStack(spacing: 6) {
            if prefs.has(.clocks) || prefs.has(.usageTab) {
                // Icons in one capsule, since words wouldn't fit beside the camera; a lit pill slides to the open tab.
                HStack(spacing: 0) {
                    tabButton("music.note", "Music", .music)
                    if prefs.has(.clocks) { tabButton("alarm", "Timer & alarm", .clocks) }
                    if prefs.has(.usageTab) { tabButton("sparkle", "AI", .ai) }
                }
                .padding(2)
                .background(Capsule().fill(.white.opacity(0.07)))
            } else {
                Text("NOW PLAYING").foregroundStyle(Theme.muted)
            }
            Spacer(minLength: notch.width)
            if let volume {
                Image(systemName: volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 8))
                    .foregroundStyle(Theme.ink)
                DotMeter(fraction: Double(volume), count: 10).frame(width: 48, height: 5)
            } else {
                switch page {
                case .music:
                    if let source = media.source {
                        let color = media.isPlaying ? Theme.accent : Theme.muted
                        Circle().fill(color).frame(width: 4, height: 4)
                        Text(source.uppercased()).foregroundStyle(color)
                    }
                case .clocks:
                    EmptyView()
                case .ai:
                    sessionsSummary
                }
            }
            NotchSettingsDots(badge: updater.state != .idle) {
                phase = .closed
                openSettings()
            }
        }
        .font(Theme.label)
        .lineLimit(1)
    }

    /// A colored dot and count per pending state ("● 1  ● 2"), "ALL DONE", or "LIMITS" with no sessions to list.
    /// Words wouldn't fit beside the camera; the rows below spell the states out.
    @ViewBuilder private var sessionsSummary: some View {
        let pending = [AgentSession.State.working, .waiting, .failed].compactMap { state -> (AgentSession.State, Int)? in
            let count = agents.sessions.filter { $0.state == state }.count
            return count > 0 ? (state, count) : nil
        }
        if agents.sessions.isEmpty {
            Text("LIMITS").foregroundStyle(Theme.muted)
        } else if pending.isEmpty {
            Circle().fill(Theme.done).frame(width: 4, height: 4)
            Text("ALL DONE").foregroundStyle(Theme.done)
        } else {
            HStack(spacing: 8) {
                ForEach(pending, id: \.0) { state, count in
                    HStack(spacing: 4) {
                        Circle().fill(state.color).frame(width: 4, height: 4)
                        Text("\(count)").foregroundStyle(state.color)
                    }
                    .help("\(count) \(state.label)")
                }
            }
        }
    }

    /// The open tab's icon turns orange on a lit pill.
    private func tabButton(_ symbol: String, _ name: String, _ value: Tab) -> some View {
        tabButton(name, value) { Image(systemName: symbol).font(.system(size: 9.5, weight: .semibold)) }
    }

    private func tabButton(_ name: String, _ value: Tab, glyph: () -> some View) -> some View {
        NotchTabButton(name: name, selected: page == value, space: tabSpace, glyph: glyph()) {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) { tab = value }
            if value == .ai { usage.refreshIfStale() }
        }
    }

    /// Laid out like the Dynamic Island's player: art, title and a waveform on top, the seek bar between
    /// its times, and large bare controls underneath, all tinted with the art's color.
    private var musicPage: some View {
        let tint = media.tint
        return VStack(spacing: 8) {
            HStack(spacing: 12) {
                Color.clear.frame(width: Self.artSide, height: Self.artSide)  // The floating art lands here.
                VStack(alignment: .leading, spacing: 3) {
                    Text(media.title ?? "Nothing playing")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                    Text(media.artist ?? "Spotify · Music · YT Music")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.muted)
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                if playing {
                    Waveform(playing: media.isPlaying, bars: 9, colors: media.palette).frame(width: 38, height: 22)
                }
            }
            TimelineView(.animation(minimumInterval: 1, paused: !media.isPlaying)) { context in
                HStack(spacing: 10) {
                    Text(media.duration == nil ? "" : Format.clock(media.position(at: context.date)))
                        .frame(width: 30, alignment: .leading)
                    SeekBar(tint: tint).frame(height: 12)
                    Text(media.duration.map { "-" + Format.clock(max($0 - media.position(at: context.date), 0)) } ?? "")
                        .frame(width: 34, alignment: .trailing)
                }
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(Theme.muted)
            }
            HStack(spacing: 36) {
                IslandButton(symbol: "backward.fill", size: 15, action: media.previous)
                IslandButton(symbol: media.isPlaying ? "pause.fill" : "play.fill", size: 21, action: media.playPause)
                IslandButton(symbol: "forward.fill", size: 15, action: media.next)
            }
            .frame(height: 24)
            .disabled(media.source == nil)
            .opacity(media.source == nil ? 0.35 : 1)
        }
    }

    private var clocksPage: some View { NotchClocksPage() }

    @ViewBuilder private var aiPage: some View {
        if agents.sessions.isEmpty {
            usagePage
        } else {
            // Three rows show at a time; more scroll, with a fade at the bottom edge saying so.
            TimelineView(.periodic(from: .now, by: 30)) { _ in
                let list = VStack(spacing: 2) {
                    ForEach(agents.ordered, id: \.id) { session in
                        AgentRow(session: session)
                            .onTapGesture { agents.focus(session) }
                            .contextMenu {
                                Button("Remove") { withAnimation(.easeOut(duration: 0.15)) { agents.remove(session) } }
                                Button("Clear All") { withAnimation(.easeOut(duration: 0.15)) { agents.clear() } }
                            }
                    }
                }
                .environment(agents)
                if agentsScroll {
                    ScrollView(.vertical) { list.padding(.bottom, 12) }
                        .scrollIndicators(.never)
                        .mask(
                            LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.82),
                                                   .init(color: .clear, location: 1)],
                                           startPoint: .top, endPoint: .bottom)
                        )
                } else {
                    list.frame(maxHeight: .infinity, alignment: .top)
                }
            }
        }
    }

    private func message(for session: AgentSession) -> NotchMessage {
        let (title, alert): (String, Bool) = switch session.state {
        case .waiting: ("\(session.agent.name) needs you", true)
        case .failed: ("\(session.agent.name) stopped", true)
        default: ("\(session.agent.name) finished", false)
        }
        return NotchMessage(icon: session.agent.icon, title: title, detail: session.name, body: session.summary,
                            alert: alert, tint: session.state.color, tab: .ai, action: { [agents] in agents.focus(session) },
                            session: session)
    }

    private var usagePage: some View {
        HStack(alignment: .top, spacing: 24) {
            usageColumn("Claude", icon: .asset("claude"), state: usage.claude)
            usageColumn("Codex", icon: .asset("openai"), state: usage.codex)
        }
    }

    private func usageColumn(_ title: String, icon: Icon, state: LimitState) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                IconView(icon: icon).frame(width: 10, height: 10).foregroundStyle(Theme.ink)
                Text(title.uppercased()).foregroundStyle(Theme.ink)
                Spacer(minLength: 0)
                if state.error != nil, !state.windows.isEmpty {
                    Text("STALE").foregroundStyle(Theme.muted)
                } else if let plan = state.plan {
                    Text(plan.uppercased()).foregroundStyle(Theme.accent)
                }
            }
            .font(Theme.label)
            if state.windows.isEmpty {
                Text(state.error ?? "Loading…").font(Theme.body).foregroundStyle(Theme.muted).lineLimit(2)
            } else {
                ForEach(state.windows.prefix(2), id: \.label) { LimitRow(window: $0, valueSize: 15) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .contentShape(Rectangle())
        .contextMenu { Button("Refresh Usage", action: usage.refresh) }
    }

    // MARK: Pointer

    /// A short delay before opening lets the pointer cross the notch on its way to the menu bar;
    /// a longer one before closing forgives brief slips off the edge.
    private func hover(_ inside: Bool) {
        self.inside = inside
        hoverWork?.cancel()
        // A card stays put while the pointer is on it, so it can be read and its button reached,
        // and goes a moment after the pointer leaves. Clicking or swiping down still opens the notch.
        if cardPeek {
            peekWork?.cancel()
            if !inside { dismissPeek(after: Self.cardLinger) }
            return
        }
        if inside && !prefs.has(.hover) { return }
        let work = DispatchWorkItem { inside ? open(haptic: true) : close() }
        hoverWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (inside ? 0.12 : 0.3), execute: work)
    }

    private func open(haptic: Bool = false) {
        hoverWork?.cancel()
        guard phase != .open, ringing == nil else { return }
        peekWork?.cancel()
        if haptic { tap() }
        // It opens on the tab picked last, unless a note just showed: then it opens on the note's tab.
        if let noteTab, noteTab.until > Date() {
            tab = noteTab.tab
        }
        phase = .open
    }

    private func close() {
        // Stay open while a button is held, so a scrub that strays off the edge isn't cut short,
        // and while a time is being typed.
        if NSEvent.pressedMouseButtons != 0 || clocks.editing != nil { return hover(false) }
        phase = .closed
    }

    private func peek(_ message: NotchMessage? = nil, for seconds: Double? = nil) {
        // A new track or a battery note doesn't push an agent's card away before it's been seen,
        // and a new track doesn't push a device's card away either.
        guard phase != .open, message?.session != nil || agentPeek == nil, message != nil || devicePeek == nil else { return }
        self.message = message
        phase = .peek
        let seconds = seconds ?? (message == nil ? 3 : 4)
        // A new track has no message and belongs to the music tab.
        noteTab = (message?.tab ?? .music, Date() + seconds + Self.noteLinger)
        if message?.session != nil || message?.device == true {
            alertTap(message?.session?.state == .waiting ? .levelChange : .generic)
            // The pointer may already rest on the notch; then the card waits for it to leave.
            if inside { peekWork?.cancel(); return }
        }
        dismissPeek(after: seconds)
    }

    /// A device change as a card, if its switch is on. A card with a button stays a little longer.
    private func show(_ event: DeviceEvent) {
        guard prefs.has(event.feature) else { return }
        peek(NotchMessage(icon: .symbol(event.symbol), title: event.title, detail: event.detail, alert: event.alert,
                          action: event.action, device: true, button: event.button),
             for: event.button == nil ? 3.5 : 6)
    }

    private func dismissPeek(after seconds: Double) {
        peekWork?.cancel()
        let work = DispatchWorkItem { if phase == .peek { phase = .closed } }
        peekWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    /// How long an agent's card shows: a request for attention much longer than a finished reply.
    private static func cardDuration(_ state: AgentSession.State) -> Double {
        state == .waiting ? 30 : 10
    }

    /// Clicking a note acts on it (an agent's note brings its terminal forward); otherwise a click opens the notch.
    private func click() {
        if phase == .peek, let action = message?.action {
            action()
            phase = .closed
        } else if phase != .open {
            open()
        }
    }

    private func tap() { Haptic.play(.alignment, prefs) }

    /// Agent cards tap as they arrive; it's only felt while a finger rests on the trackpad.
    private func alertTap(_ pattern: NSHapticFeedbackManager.FeedbackPattern) { Haptic.play(pattern, prefs) }

    /// Two-finger swipes: sideways changes tracks, down opens, up closes; up and down on the open music tab
    /// can change the volume instead. Mouse wheels count each notch as its own swipe.
    private func scroll(_ event: NSEvent) {
        // The momentum after the fingers lift would repeat a swipe; a scrolling session list keeps its scrolls.
        guard event.momentumPhase.isEmpty, ringing == nil, !agentsScroll else { return }
        let wheel = !event.hasPreciseScrollingDeltas
        if event.phase == .began || wheel {
            swipe = .zero
            swiped = false
        }
        // In finger terms: positive is right and down, whatever the scroll direction setting.
        let sign: CGFloat = event.isDirectionInvertedFromDevice ? 1 : -1
        let scale: CGFloat = wheel ? 12 : 1
        let dx = event.scrollingDeltaX * sign * scale, dy = event.scrollingDeltaY * sign * scale

        // Music gestures act only where the music is showing: the closed notch (its sides show the track)
        // or the open notch on its music tab.
        let music = phase != .open || page == .music
        let volumeScroll = phase == .open && page == .music && prefs.has(.scrollVolume)
        if volumeScroll, abs(dy) > abs(dx) {
            return changeVolume(by: Float(-dy) / 300)
        }
        // Up and down on the clocks tab dial the timer's length while it's stopped, a minute or more a step.
        if phase == .open, page == .clocks, !clocks.timerActive, clocks.editing == nil, abs(dy) > abs(dx) {
            if event.phase == .began || wheel { dialed = 0 }
            dialed -= dy
            let steps = Int(dialed / 14)
            guard steps != 0 else { return }
            dialed -= CGFloat(steps) * 14
            // Each step clicks like a detent; at a minute or a day there's nothing left to turn.
            let before = clocks.duration
            clocks.dial(steps)
            if clocks.duration != before { tap() }
            return
        }
        swipe.width += dx
        swipe.height += dy
        guard !swiped else { return }
        let sideways = abs(swipe.width) > abs(swipe.height) * 1.5
        let upright = abs(swipe.height) > abs(swipe.width) * 1.5
        if prefs.has(.swipeTracks), music, playing, sideways, abs(swipe.width) > 50 {
            swiped = true
            swipe.width < 0 ? media.next() : media.previous()
            tap()
        } else if prefs.has(.swipeOpen), upright, abs(swipe.height) > 30 {
            if swipe.height < 0, phase == .peek {
                swiped = true
                peekWork?.cancel()
                phase = .closed
                tap()
            } else if swipe.height > 0, phase != .open {
                swiped = true
                open(haptic: true)
            } else if swipe.height < 0, phase == .open, !volumeScroll {
                swiped = true
                phase = .closed
            }
        }
    }

    private func changeVolume(by delta: Float) {
        guard let current = volume ?? SystemVolume.level, let level = SystemVolume.set(current + delta) else { return }
        volume = level
        volumeWork?.cancel()
        let work = DispatchWorkItem { volume = nil }
        volumeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }
}

/// A device, network, drive or display change as a card under the notch: its symbol on a disc, what it is
/// and what happened, and a button when there's something to do, like Eject.
struct DeviceAlert: View {
    let message: NotchMessage
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(.white.opacity(0.1))
                IconView(icon: message.icon)
                    .frame(width: message.isBattery ? 23 : 17, height: 17)
                    .foregroundStyle(message.alert ? Theme.accent : Theme.ink)
            }
            .frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(message.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Text(message.detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(message.alert ? Theme.accent : Theme.muted)
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            if let meter = message.meter {
                DotMeter(fraction: meter, count: 10, tint: message.alert ? Theme.accent : Theme.ink)
                    .frame(width: 64, height: 6)
            }
            if let button = message.button {
                Button {
                    button.action()
                    dismiss()
                } label: {
                    Text(button.title)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 13)
                        .frame(height: 24)
                        .background(Capsule().fill(Theme.ink))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 4)
    }
}

/// A finished reply or a request for attention, as a card under the notch: the agent's mark with a state dot,
/// the project and what happened, the start of the reply, and an Open button. Clicking anywhere on it brings the
/// terminal forward.
struct AgentAlert: View {
    let session: AgentSession

    private var headline: String {
        switch session.state {
        case .waiting: "Needs you"
        case .failed: "Stopped"
        case .working: "Running"
        case .done: "Finished"
        }
    }

    private var fallback: String {
        switch session.state {
        case .waiting: "Waiting for your answer in the terminal"
        case .failed: "The reply stopped with an error"
        case .working: "Working on it"
        case .done: "Reply finished"
        }
    }

    var body: some View {
        let color = session.state.color
        HStack(spacing: 12) {
            AgentBadge(agent: session.agent, state: session.state)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(session.name)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .layoutPriority(1)
                    if let place = session.place {
                        Text(place).font(.system(size: 11)).foregroundStyle(Theme.muted)
                    }
                    Text(headline.uppercased())
                        .font(Theme.label.weight(.bold))
                        .foregroundStyle(color)
                }
                .lineLimit(1)
                Text(session.summary ?? fallback)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Text("Open")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.black)
                .padding(.horizontal, 13)
                .frame(height: 24)
                .background(Capsule().fill(color))
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 4)
    }
}

/// The agent's mark on a soft disc of its brand color, with a dot for the session's state.
/// Waiting on you, a ring pulses out from it; while it works, an arc circles it.
private struct AgentBadge: View {
    let agent: Agent
    let state: AgentSession.State
    var side: CGFloat = 36
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    private var brand: Color { agent == .claude ? Theme.claude : Theme.ink }

    var body: some View {
        ZStack {
            if state == .waiting, !reduceMotion {
                Circle()
                    .stroke(state.color, lineWidth: 1.5)
                    .scaleEffect(pulse ? 1.45 : 1)
                    .opacity(pulse ? 0 : 0.8)
                    .onAppear {
                        withAnimation(.easeOut(duration: 1.3).repeatForever(autoreverses: false)) { pulse = true }
                    }
            }
            if state == .working, !reduceMotion {
                // An arc circling the badge while the agent works.
                Circle()
                    .trim(from: 0, to: 0.28)
                    .stroke(state.color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    .padding(-2.5)
                    .rotationEffect(.degrees(pulse ? 360 : 0))
                    .onAppear {
                        withAnimation(.linear(duration: 1.1).repeatForever(autoreverses: false)) { pulse = true }
                    }
            }
            Circle().fill(brand.opacity(0.16))
            IconView(icon: agent.icon).frame(width: side * 0.5, height: side * 0.5).foregroundStyle(brand)
        }
        .frame(width: side, height: side)
        .overlay(alignment: .bottomTrailing) {
            let dot = max(8, side * 0.28)
            Circle().fill(state.color).overlay(Circle().stroke(.black, lineWidth: 2))
                .frame(width: dot, height: dot)
            .offset(x: 1, y: 1)
        }
    }
}

/// One session on the AI tab, in the agent cards' style: the badge, the project and its state, the start of the reply,
/// and how long ago it changed. Hovering lights the row and offers to remove it; clicking brings the terminal forward.
private struct AgentRow: View {
    let session: AgentSession
    @Environment(Agents.self) private var agents
    @State private var hovering = false

    private var placeholder: String {
        switch session.state {
        case .working: "Working on it…"
        case .waiting: "Waiting for your answer"
        case .done: "Reply finished"
        case .failed: "Stopped with an error"
        }
    }

    var body: some View {
        let color = session.state.color
        let age = -session.since.timeIntervalSinceNow
        HStack(spacing: 10) {
            AgentBadge(agent: session.agent, state: session.state, side: 26)
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(session.name)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .layoutPriority(1)
                    if let place = session.place {
                        Text(place).font(.system(size: 10.5)).foregroundStyle(Theme.muted)
                    }
                    Text(session.state.label.uppercased())
                        .font(Theme.label.weight(.bold))
                        .foregroundStyle(color)
                }
                Text(session.summary ?? placeholder)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.muted)
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            if hovering {
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { agents.remove(session) }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.muted)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Remove")
            } else if age >= 60 {
                Text(Format.duration(age))
                    .font(.system(size: 10, weight: .medium).monospacedDigit())
                    .foregroundStyle(Theme.muted)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 32)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(hovering ? .white.opacity(0.07) : session.state == .waiting ? color.opacity(0.08) : .clear)
        )
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onHover { hovering = $0 }
        .help(session.summary ?? session.agent.name)
    }
}

/// A bare white control glyph, like the Dynamic Island's, that dims while pressed.
private struct IslandButton: View {
    let symbol: String
    let size: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 32, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(IslandPress())
    }
}

private struct IslandPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Theme.ink.opacity(configuration.isPressed ? 0.5 : 1))
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// A tap on the Force Touch trackpad, when haptics are on. macOS only plays it while a finger rests on the trackpad.
enum Haptic {
    static func play(_ pattern: NSHapticFeedbackManager.FeedbackPattern, _ prefs: Preferences) {
        if prefs.has(.haptics) { NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now) }
    }
}

/// One icon in the tab capsule. The open tab sits on the shared lit pill; the others light up under the pointer.
private struct NotchTabButton<Glyph: View>: View {
    let name: String
    let selected: Bool
    let space: Namespace.ID
    let glyph: Glyph
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        glyph
            .foregroundStyle(selected ? Theme.accent : hovering ? Theme.ink : Theme.muted)
            .frame(width: 26, height: 18)
            .background {
                if selected {
                    Capsule()
                        .fill(Theme.accent.opacity(0.18))
                        .overlay(Capsule().strokeBorder(Theme.accent.opacity(0.25), lineWidth: 0.5))
                        .matchedGeometryEffect(id: "tab", in: space)
                }
            }
            .contentShape(Capsule())
            .onHover { hovering = $0 }
            .onTapGesture(perform: action)
            .help(name)
    }
}

/// A gear in a round button matching the tab capsule, which opens Settings. An orange dot means an update is waiting.
private struct NotchSettingsDots: View {
    var badge = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Image(systemName: "gearshape.fill")
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(hovering ? Theme.ink : Theme.muted)
            .frame(width: 22, height: 22)
        .background(Circle().fill(.white.opacity(hovering ? 0.12 : 0.07)))
        .overlay(alignment: .topTrailing) {
            if badge {
                Circle().fill(Theme.accent).frame(width: 6, height: 6)
                    .overlay(Circle().strokeBorder(.black, lineWidth: 1.2))
                    .offset(x: 1, y: -1)
            }
        }
        .contentShape(Circle())
        .onHover { over in withAnimation(.easeOut(duration: 0.12)) { hovering = over } }
        .onTapGesture(perform: action)
        .help(badge ? "Settings · an update is ready" : "Settings")
        .padding(.leading, 4)
    }
}

private extension AnyTransition {
    /// Contents fade, sharpen and grow in from the notch.
    static var notchContent: AnyTransition {
        .modifier(active: NotchContentReveal(progress: 0), identity: NotchContentReveal(progress: 1))
    }
}

private struct NotchContentReveal: ViewModifier {
    let progress: CGFloat

    func body(content: Content) -> some View {
        content
            .opacity(progress)
            .blur(radius: (1 - progress) * 6)
            .scaleEffect(0.9 + 0.1 * progress, anchor: .top)
    }
}
