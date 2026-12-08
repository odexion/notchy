import ServiceManagement
import SwiftUI

/// A narrow column of pages on the left and the chosen page on the right, so each page stays short enough to read.
struct SettingsView: View {
    static let size = CGSize(width: 680, height: 600)
    private static let navWidth: CGFloat = 196
    private static let rowHeight: CGFloat = 34

    @Environment(Preferences.self) private var prefs
    @Environment(Updater.self) private var updater
    @Environment(AIUsage.self) private var usage
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var hookError: String?

    var body: some View {
        HStack(spacing: 0) {
            navigation
            Rectangle().fill(.white.opacity(0.06)).frame(width: 1)
            page
        }
        .toggleStyle(DotToggleStyle())
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Color(white: 0.055))
        .preferredColorScheme(.dark)
    }

    // MARK: Navigation

    private var navigation: some View {
        @Bindable var prefs = prefs
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("NOTCHY").font(Theme.display(30)).kerning(3).foregroundStyle(Theme.ink)
                HStack(spacing: 6) {
                    Circle().fill(Theme.accent).frame(width: 5, height: 5)
                    Text("Settings").font(Theme.label).foregroundStyle(Theme.muted)
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 26)

            navGroup("Notch", isOn: $prefs.notch, pages: SettingsPage.notchPages)

            Spacer()

            navItem(.general).padding(.horizontal, 6).padding(.bottom, 14)

            Text("VERSION \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "DEV")")
                .font(Theme.label)
                .foregroundStyle(Theme.muted.opacity(0.6))
                .padding(.horizontal, 10)
        }
        .padding(.horizontal, 12)
        .padding(.top, 52)
        .padding(.bottom, 20)
        .frame(width: Self.navWidth, alignment: .leading)
        .frame(maxHeight: .infinity)
        .background(Color(white: 0.035))
    }

    /// The notch's pages in a framed group, headed by the switch that turns it on.
    private func navGroup(_ title: String, isOn: Binding<Bool>, pages: [SettingsPage]) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 6) {
                Circle().fill(isOn.wrappedValue ? Theme.accent : Theme.muted.opacity(0.5)).frame(width: 5, height: 5)
                Text(title.uppercased()).font(Theme.label).foregroundStyle(isOn.wrappedValue ? Theme.ink : Theme.muted)
                Spacer()
                Toggle("", isOn: isOn)
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            ForEach(pages, id: \.self) { navItem($0).opacity(isOn.wrappedValue ? 1 : 0.5) }
        }
        .padding(6)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.white.opacity(0.03))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.06), lineWidth: 0.6))
        )
    }

    private func navItem(_ page: SettingsPage) -> some View {
        let selected = prefs.settingsPage == page
        return HStack(spacing: 10) {
            Image(systemName: page.icon)
                .font(.system(size: 11, weight: .medium))
                .frame(width: 16)
                .foregroundStyle(selected ? Theme.accent : Theme.muted)
            Text(page.title).font(Theme.body).foregroundStyle(selected ? Theme.ink : Theme.muted)
            Spacer()
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(selected ? 0.07 : 0)))
        .contentShape(Rectangle())
        .onTapGesture { prefs.settingsPage = page }
    }

    /// A page of the notch while the notch is switched off.
    private func pageOff(_ page: SettingsPage) -> Bool { page != .general && !prefs.notch }

    // MARK: Pages

    @ViewBuilder
    private var page: some View {
        @Bindable var prefs = prefs
        let current = prefs.settingsPage
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text(current.title).font(.system(size: 20, weight: .semibold, design: .monospaced)).foregroundStyle(Theme.ink)
                Text(current.subtitle).font(Theme.body).foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 4)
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
        .padding(.horizontal, 28)
        .padding(.top, 48)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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
                Text(title).font(Theme.body).foregroundStyle(Theme.ink)
                Text(detail)
                    .font(.system(size: 10, design: .monospaced))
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

    /// The widget's card look, reused for settings groups.
    func panel() -> some View {
        background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(LinearGradient(colors: [Color(white: 0.12), Color(white: 0.085)], startPoint: .top, endPoint: .bottom))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(.white.opacity(0.07), lineWidth: 0.6)
                )
        )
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
