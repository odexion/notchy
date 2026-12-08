import ServiceManagement
import SwiftUI

/// A home of cards, one per page, each with a stippled picture, its number and how many of its switches are on.
/// A card opens its page, which keeps the card as a banner on top.
struct SettingsView: View {
    static let size = CGSize(width: 760, height: 640)
    private static let pad: CGFloat = 28
    private static let gap: CGFloat = 12

    @Environment(Preferences.self) private var prefs
    @Environment(Updater.self) private var updater
    @Environment(AIUsage.self) private var usage
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var hookError: String?

    var body: some View {
        ZStack {
            if let page = prefs.settingsPage {
                detail(page).transition(.opacity.combined(with: .scale(scale: 0.985)))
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
        let columns = Array(repeating: GridItem(.flexible(), spacing: Self.gap), count: 3)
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
                ForEach(SettingsPage.allCases, id: \.self) { page in
                    PageCard(page: page, status: status(page), alert: page == .general && updater.state != .idle,
                             dimmed: pageOff(page)) {
                        prefs.settingsPage = page
                    }
                }
            }
        }
        .padding(.horizontal, Self.pad)
        .padding(.top, 44)
        .padding(.bottom, Self.pad)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// The corner of a card: how many of its switches are on, or the version and any waiting update.
    private func status(_ page: SettingsPage) -> String {
        if page == .general {
            if case .available(let version) = updater.state { return "\(version) READY" }
            return "V\(updater.current)"
        }
        let on = page.features.filter(prefs.has).count
        return "\(on) OF \(page.features.count) ON"
    }

    /// A page of the notch while the notch is switched off.
    private func pageOff(_ page: SettingsPage) -> Bool { page != .general && !prefs.notch }

    // MARK: Pages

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
                content(for: current).padding(.bottom, 24)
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

    @ViewBuilder
    private func content(for page: SettingsPage) -> some View {
        switch page {
        case .notch: notch
        case .tabs: tabs
        case .gestures: featureSection("On the notch", NotchFeature.gestures)
        case .activities: activities
        case .agents: agents
        case .general: general
        }
    }

    private var notch: some View {
        @Bindable var prefs = prefs
        return VStack(alignment: .leading, spacing: 22) {
            section("Display") {
                row("Display", "Built-in uses the main display while the lid is closed") {
                    SegmentedPicker(selection: $prefs.notchDisplay, options: [(.notched, "Built-in"), (.main, "Main"), (.all, "All")])
                }
            }
            featureSection("Opening", NotchFeature.behavior)
        }
    }

    /// Music is the notch's home and always there; the other tabs join it as icons beside the camera.
    private var tabs: some View {
        section("In the open notch", trailing: "icons beside the camera") {
            row("Music", "The player, where the notch opens. Always there") {
                Text("ALWAYS").font(Theme.label).foregroundStyle(Theme.muted)
            }
            ForEach(NotchFeature.tabs, id: \.self) { feature in
                divider
                featureRow(feature)
            }
        }
    }

    private var agents: some View {
        VStack(alignment: .leading, spacing: 22) {
            featureSection("Agents", NotchFeature.agents, trailing: "chats in your terminal")
            if let hookError {
                Text(hookError).font(Theme.body).foregroundStyle(Theme.accent).padding(.horizontal, 4)
            }
        }
    }

    /// Every alert the notch drops down with. Agent replies come with their agent's switch, so they link there.
    private var activities: some View {
        VStack(alignment: .leading, spacing: 22) {
            featureSection("Music & clocks", NotchFeature.musicAndClocks)
            featureSection("Mac", NotchFeature.system)
            featureSection("Devices", NotchFeature.devices)
            section("AI") {
                featureRow(.limits)
                divider
                row("Agent replies", "When Claude Code or Codex finishes or needs you. Comes with each agent's switch") {
                    Text("AI AGENTS ›")
                        .font(Theme.label)
                        .foregroundStyle(Theme.accent)
                        .contentShape(Rectangle())
                        .onTapGesture { prefs.settingsPage = .agents }
                }
            }
        }
    }

    private var general: some View {
        VStack(alignment: .leading, spacing: 22) {
            section("Updates", trailing: "version \(updater.current)") {
                row(updateTitle, updateDetail) { updateControl }
            }
            section("AI limits") {
                row("Refresh now", "Claude and Codex limits refresh on their own every 5 minutes while the AI tab or the limit warnings are on") {
                    pillButton("Refresh", action: usage.refresh)
                }
            }
            section("Notchy") { generalRows }
        }
    }

    private var updateTitle: String {
        switch updater.state {
        case .idle: "Check for updates"
        case .available(let version): "Notchy \(version) is ready"
        case .installing: "Downloading the update…"
        }
    }

    private var updateDetail: String {
        switch updater.state {
        case .idle: updater.note ?? "Notchy checks at launch and every 6 hours, and shows a card in the notch when there's a new version"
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
            pillButton("Restart to update", tint: Theme.accent, action: updater.install)
        case .installing:
            DotSpinner().frame(width: 14, height: 14)
        }
    }

    private var generalRows: some View {
        VStack(spacing: 0) {
            row("Launch at login", "Opens Notchy when you log in to your Mac") {
                Toggle("", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in
                        try? enabled ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                        launchAtLogin = SMAppService.mainApp.status == .enabled
                    }
            }
            divider
            row("Quit Notchy", "Closes the notch until you open Notchy again. Opening it while it runs shows Settings") {
                pillButton("Quit") { NSApp.terminate(nil) }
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

/// One page on Settings' home, after the stippled feature cards in the reference: a two-line name and a quiet
/// line under it at the top, its number in the corner, the picture filling the middle, and a footer.
private struct PageCard: View {
    let page: SettingsPage
    let status: String
    var alert = false
    var dimmed = false
    let action: () -> Void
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
            // Larger than its space, so the picture spills to the card's edges like the reference's.
            Stipple(shape: page.stipple, glow: hovering ? 1 : 0.7)
                .scaleEffect(1.3)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack(spacing: 6) {
                Capsule().fill(Theme.ink.opacity(0.85)).frame(width: 11, height: 4)
                Text("Notchy").font(.system(size: 10.5, weight: .medium)).foregroundStyle(Theme.ink.opacity(0.85))
                Spacer(minLength: 4)
                if alert { Circle().fill(Theme.accent).frame(width: 4, height: 4) }
                Text(status).font(Theme.label).foregroundStyle(alert ? Theme.accent : Theme.muted)
            }
        }
        .padding(16)
        .frame(height: 262)
        .cardSurface(lit: hovering)
        .scaleEffect(hovering ? 1.012 : 1)
        .opacity(dimmed ? 0.45 : 1)
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .onHover { over in withAnimation(.easeOut(duration: 0.18)) { hovering = over } }
        .onTapGesture(perform: action)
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
                    .padding(.horizontal, 10)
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
