import ServiceManagement
import SwiftUI

/// One screen of cards, one per part of Notchy, each with a still stippled picture behind it, its number and its
/// switches right on it. Only Live Activities, with too many switches for a card, opens a page of its own.
struct SettingsView: View {
    static let size = CGSize(width: 780, height: 724)
    private static let pad: CGFloat = 28
    private static let gap: CGFloat = 12

    @Environment(Preferences.self) private var prefs
    @Environment(Updater.self) private var updater
    @Environment(AIUsage.self) private var usage
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var hookError: String?

    var body: some View {
        ZStack {
            if prefs.settingsPage == .activities {
                detail(.activities).transition(.opacity.combined(with: .scale(scale: 0.985)))
            } else {
                home.transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: prefs.settingsPage)
        .toggleStyle(DotToggleStyle())
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Color(white: 0.03))
        .preferredColorScheme(.dark)
    }

    // MARK: Home

    private var home: some View {
        @Bindable var prefs = prefs
        let columns = Array(repeating: GridItem(.flexible(), spacing: Self.gap, alignment: .top), count: 3)
        return VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Settings").font(.system(size: 20, weight: .light)).foregroundStyle(Theme.ink)
                    Text("Notchy \(updater.current)").font(.system(size: 11)).foregroundStyle(Theme.muted)
                }
                Spacer()
                HStack(spacing: 8) {
                    Text(prefs.notch ? "NOTCH ON" : "NOTCH OFF")
                        .font(Theme.label)
                        .foregroundStyle(prefs.notch ? Theme.ink : Theme.muted)
                    Toggle("", isOn: $prefs.notch)
                }
            }
            LazyVGrid(columns: columns, spacing: Self.gap) {
                card(.notch) {
                    line("Display", "Built-in uses the main display while the lid is closed") {
                        SegmentedPicker(selection: $prefs.notchDisplay, options: [(.notched, "Built-in"), (.main, "Main"), (.all, "All")])
                    }
                    switches(NotchFeature.behavior)
                }
                card(.tabs) {
                    line("Music", "The player, where the notch opens. Always there") {
                        Text("ALWAYS").font(Theme.label).foregroundStyle(Theme.muted)
                    }
                    switches(NotchFeature.tabs)
                }
                card(.gestures) { switches(NotchFeature.gestures) }
                card(.activities, open: { prefs.settingsPage = .activities }) {
                    ForEach(Self.activityGroups, id: \.0) { name, features in
                        line(name, nil) {
                            Text(count(features)).font(Theme.label).foregroundStyle(Theme.muted)
                        }
                    }
                }
                card(.agents) {
                    switches(NotchFeature.agents)
                    if let hookError {
                        Text(hookError)
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.accent)
                            .lineLimit(2)
                            .padding(.top, 4)
                    } else {
                        line("Replies", "When Claude Code or Codex finishes or needs you, it drops down from the notch") {
                            Text("WITH EACH").font(Theme.label).foregroundStyle(Theme.muted)
                        }
                    }
                }
                card(.general) { general }
            }
        }
        .padding(.horizontal, Self.pad)
        .padding(.top, 44)
        .padding(.bottom, Self.pad)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private static let activityGroups: [(String, [NotchFeature])] = [
        ("Music & clocks", NotchFeature.musicAndClocks), ("Mac", NotchFeature.system),
        ("Devices", NotchFeature.devices), ("AI limits", [.limits]),
    ]

    private func card(_ page: SettingsPage, open: (() -> Void)? = nil, @ViewBuilder rows: @escaping () -> some View) -> some View {
        let alert = page == .general && updater.state != .idle
        return SettingsCard(page: page, status: open == nil ? status(page) : "\(count(page.features)) · OPEN ›",
                            alert: alert, dimmed: pageOff(page), open: open, rows: rows)
    }

    private func count(_ features: [NotchFeature]) -> String {
        "\(features.filter(prefs.has).count) OF \(features.count)"
    }

    /// The corner of a card: how many of its switches are on, or the version and any waiting update.
    private func status(_ page: SettingsPage) -> String {
        if page == .general {
            if case .available(let version) = updater.state { return "\(version) READY" }
            return "V\(updater.current)"
        }
        if page.features.isEmpty { return "" }
        return "\(count(page.features)) ON"
    }

    /// A part of the notch while the notch is switched off.
    private func pageOff(_ page: SettingsPage) -> Bool { page != .general && !prefs.notch }

    private func switches(_ features: [NotchFeature]) -> some View {
        ForEach(features, id: \.self) { feature in
            line(feature.title, feature.detail) {
                Toggle("", isOn: Binding(get: { prefs.notchFeatures.contains(feature) }, set: { _ in toggle(feature) }))
            }
        }
    }

    /// A setting on a card: its name and its control, with the longer explanation on hover.
    private func line(_ title: String, _ detail: String?, @ViewBuilder control: () -> some View) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 6)
            control()
        }
        .frame(height: 27)
        .contentShape(Rectangle())
        .help(detail ?? "")
    }

    @ViewBuilder private var general: some View {
        line(updateTitle, updateDetail) { updateControl }
        line("Launch at login", "Opens Notchy when you log in to your Mac") {
            Toggle("", isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) { _, enabled in
                    try? enabled ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                    launchAtLogin = SMAppService.mainApp.status == .enabled
                }
        }
        line("AI limits", "Claude and Codex limits refresh on their own every 5 minutes while the AI tab or the limit warnings are on") {
            pillButton("Refresh", action: usage.refresh)
        }
        line("Notchy", "Closes the notch until you open Notchy again. Opening it while it runs shows Settings") {
            pillButton("Quit") { NSApp.terminate(nil) }
        }
    }

    private var updateTitle: String {
        switch updater.state {
        case .idle: updater.note ?? "Updates"
        case .available(let version): "\(version) is ready"
        case .installing: "Downloading…"
        }
    }

    private var updateDetail: String {
        switch updater.state {
        case .idle: "Notchy checks at launch and every 6 hours, and shows a card in the notch when there's a new version"
        case .available: "Notchy restarts to finish updating. Everything you've set stays as it is"
        case .installing: "Notchy restarts on its own once it's done"
        }
    }

    @ViewBuilder private var updateControl: some View {
        switch updater.state {
        case .idle:
            if updater.checking {
                Text("CHECKING…").font(Theme.label).foregroundStyle(Theme.muted)
            } else {
                pillButton("Check") { updater.check(manual: true) }
            }
        case .available:
            pillButton("Restart", tint: Theme.accent, action: updater.install)
        case .installing:
            DotSpinner().frame(width: 14, height: 14)
        }
    }

    // MARK: Live Activities

    private func detail(_ current: SettingsPage) -> some View {
        @Bindable var prefs = prefs
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.left").font(.system(size: 10, weight: .semibold))
                Text("All settings").font(.system(size: 11.5))
            }
            .foregroundStyle(Theme.muted)
            .contentShape(Rectangle())
            .onTapGesture { prefs.settingsPage = nil }
            .padding(.bottom, 14)

            banner(current)
                .padding(.bottom, 20)

            if pageOff(current) {
                offNotice("Notch", isOn: $prefs.notch)
            }

            ScrollView {
                activities.padding(.bottom, 24)
            }
            .scrollIndicators(.never)
            .dimmed(pageOff(current))
        }
        .padding(.horizontal, Self.pad)
        .padding(.top, 44)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// The page's card laid on its side: words on the left, its picture spilling out on the right.
    private func banner(_ page: SettingsPage) -> some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text(page.cardTitle.replacingOccurrences(of: "\n", with: " "))
                    .font(.system(size: 20, weight: .light))
                    .foregroundStyle(Theme.ink)
                Text(page.subtitle).font(.system(size: 11.5)).foregroundStyle(Theme.muted)
                Spacer(minLength: 0)
                Text(status(page)).font(Theme.label).foregroundStyle(Theme.muted)
            }
            .padding(18)
            Spacer(minLength: 0)
            ZStack(alignment: .topTrailing) {
                Stipple(shape: page.stipple).frame(width: 210, height: 210).offset(x: 20, y: -30)
                Text(page.index).font(Theme.label).foregroundStyle(Theme.muted).padding(14)
            }
            .frame(width: 220, height: 112, alignment: .topTrailing)
            .clipped()
        }
        .frame(height: 112)
        .cardSurface()
    }

    /// Every alert the notch drops down with. Agent replies come with their agent's switch, so they point there.
    private var activities: some View {
        VStack(alignment: .leading, spacing: 22) {
            featureSection("Music & clocks", NotchFeature.musicAndClocks)
            featureSection("Mac", NotchFeature.system)
            featureSection("Devices", NotchFeature.devices)
            section("AI") {
                featureRow(.limits)
                divider
                row("Agent replies", "When Claude Code or Codex finishes or needs you. Comes with each agent's switch") {
                    Text("‹ AI AGENTS")
                        .font(Theme.label)
                        .foregroundStyle(Theme.accent)
                        .contentShape(Rectangle())
                        .onTapGesture { prefs.settingsPage = nil }
                }
            }
        }
    }

    // MARK: Pieces

    private func featureSection(_ title: String, _ features: [NotchFeature], trailing: String? = nil) -> some View {
        section(title, trailing: trailing) {
            ForEach(Array(features.enumerated()), id: \.element) { index, feature in
                if index > 0 { divider }
                featureRow(feature)
            }
        }
    }

    private func featureRow(_ feature: NotchFeature) -> some View {
        row(feature.title, feature.detail) {
            Toggle("", isOn: Binding(get: { prefs.notchFeatures.contains(feature) }, set: { _ in toggle(feature) }))
        }
    }

    /// Says why the page is faded, with a shortcut to the switch in the list.
    private func offNotice(_ group: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "power").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.accent)
            Text("The \(group.lowercased()) is off").font(Theme.body).foregroundStyle(Theme.ink)
            Spacer()
            pillButton("Turn on") {
                withAnimation(.easeOut(duration: 0.15)) { isOn.wrappedValue = true }
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 40)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.accent.opacity(0.1)))
        .padding(.bottom, 18)
    }

    /// Agent switches also add or remove Notchy's hooks; if that fails the switch goes back and says why.
    private func toggle(_ feature: NotchFeature) {
        prefs.toggle(feature)
        guard let agent = Agent.allCases.first(where: { $0.feature == feature }) else { return }
        hookError = AgentHooks.set(agent, enabled: prefs.notchFeatures.contains(feature))
        if hookError != nil { prefs.toggle(feature) }
    }

    private func pillButton(_ title: String, tint: Color = Theme.ink, action: @escaping () -> Void) -> some View {
        Text(title.uppercased())
            .font(Theme.label)
            .foregroundStyle(.black)
            .padding(.horizontal, 10)
            .frame(height: 20)
            .background(Capsule().fill(tint))
            .contentShape(Capsule())
            .onTapGesture(perform: action)
    }

    private func section(_ title: String, trailing: String? = nil, @ViewBuilder rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionLabel(title, trailing: trailing)
            group(rows: rows)
        }
    }

    private func group(@ViewBuilder rows: () -> some View) -> some View {
        VStack(spacing: 0) { rows() }
            .padding(.vertical, 4)
            .panel()
    }

    private var divider: some View {
        Rectangle().fill(.white.opacity(0.05)).frame(height: 1).padding(.horizontal, 14)
    }

    private func sectionLabel(_ title: String, trailing: String? = nil) -> some View {
        HStack(spacing: 6) {
            Circle().fill(Theme.accent).frame(width: 4, height: 4)
            Text(title.uppercased()).foregroundStyle(Theme.muted)
            Spacer()
            if let trailing { Text(trailing.uppercased()).foregroundStyle(Theme.muted.opacity(0.7)) }
        }
        .font(Theme.label)
        .padding(.horizontal, 4)
        .padding(.bottom, 8)
    }

    /// A setting with its explanation under it. `nested` marks one that only matters while the one above it is on.
    private func row(_ title: String, _ detail: String, nested: Bool = false,
                     @ViewBuilder control: () -> some View) -> some View {
        HStack(spacing: 14) {
            if nested {
                Image(systemName: "arrow.turn.down.right")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(Theme.muted)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 12.5)).foregroundStyle(Theme.ink)
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            control()
        }
        .padding(.vertical, 11)
        .padding(.leading, nested ? 18 : 14)
        .padding(.trailing, 14)
    }
}

private extension View {
    /// Faded and out of reach while the switch it depends on is off.
    func dimmed(_ off: Bool) -> some View {
        opacity(off ? 0.4 : 1).disabled(off)
    }

    /// Settings groups in the same dark card as the home's.
    func panel() -> some View { cardSurface(radius: 16) }
}

extension View {
    /// Near-black, a faint lift at the top and a hairline edge, like the cards on Settings' home.
    func cardSurface(radius: CGFloat = 18, lit: Bool = false) -> some View {
        background(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(LinearGradient(colors: [Color(white: lit ? 0.1 : 0.075), Color(white: 0.045)], startPoint: .top, endPoint: .bottom))
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(.white.opacity(lit ? 0.14 : 0.07), lineWidth: 0.6)
                )
        )
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

/// One part of Notchy on Settings' screen, after the stippled feature cards in the reference: a two-line name and a
/// quiet line under it at the top, its number in the corner, a still picture behind, its settings at the bottom and
/// a footer. A card with a page of its own opens it when clicked.
private struct SettingsCard<Rows: View>: View {
    let page: SettingsPage
    let status: String
    var alert = false
    var dimmed = false
    var open: (() -> Void)?
    @ViewBuilder let rows: () -> Rows
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(page.cardTitle)
                        .font(.system(size: 13.5, weight: .regular))
                        .foregroundStyle(Theme.ink)
                        .lineSpacing(1)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(page.cardSubtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Text(page.index).font(Theme.label).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 8)
            VStack(spacing: 0) { rows() }
                .disabled(dimmed)
            HStack(spacing: 6) {
                Capsule().fill(Theme.ink.opacity(0.85)).frame(width: 11, height: 4)
                Text("Notchy").font(.system(size: 10.5, weight: .medium)).foregroundStyle(Theme.ink.opacity(0.85))
                Spacer(minLength: 4)
                if alert { Circle().fill(Theme.accent).frame(width: 4, height: 4) }
                Text(status).font(Theme.label).foregroundStyle(alert || (open != nil && hovering) ? Theme.accent : Theme.muted)
            }
            .padding(.top, 12)
        }
        .padding(16)
        .frame(height: 300)
        // The picture sits behind the top of the card and fades out before the settings, so they read cleanly.
        .background(alignment: .top) {
            Stipple(shape: page.stipple, glow: 0.75)
                .frame(height: 180)
                .scaleEffect(1.1)
                .padding(.top, 62)
                .mask(LinearGradient(stops: [.init(color: .black, location: 0.45), .init(color: .clear, location: 0.95)],
                                     startPoint: .top, endPoint: .bottom))
                .allowsHitTesting(false)
        }
        .cardSurface(lit: open != nil && hovering)
        .opacity(dimmed ? 0.45 : 1)
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .onHover { over in withAnimation(.easeOut(duration: 0.18)) { hovering = over } }
        .onTapGesture { open?() }
    }
}

/// A slim capsule switch with a dot knob; orange when on.
struct DotToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Capsule()
            .fill(configuration.isOn ? Theme.accent : Color(white: 0.2))
            .overlay(
                Circle()
                    .fill(configuration.isOn ? .white : Color(white: 0.55))
                    .padding(3)
                    .frame(maxWidth: .infinity, alignment: configuration.isOn ? .trailing : .leading)
            )
            .frame(width: 30, height: 17)
            .contentShape(Capsule())
            .onTapGesture {
                withAnimation(.easeOut(duration: 0.15)) { configuration.isOn.toggle() }
            }
    }
}

private struct SegmentedPicker<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(Value, String)]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { value, label in
                let selected = value == selection
                Text(label.uppercased())
                    .font(Theme.label)
                    .foregroundStyle(selected ? .black : Theme.muted)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 8)
                    .frame(height: 20)
                    .background(Capsule().fill(selected ? Theme.ink : .clear))
                    .contentShape(Capsule())
                    .onTapGesture {
                        withAnimation(.easeOut(duration: 0.15)) { selection = value }
                    }
            }
        }
        .padding(2)
        .background(Capsule().fill(Color(white: 0.16)))
    }
}
