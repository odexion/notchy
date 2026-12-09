import AppKit
import SwiftUI

@main
enum Main {
    static let delegate = AppDelegate()

    static func main() {
        // Run as an agent's hook: pass the event to the running Notchy and quit without starting the app.
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: AgentHooks.marker), i + 1 < args.count {
            return AgentHooks.forward(args[i + 1])
        }
        let app = NSApplication.shared
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let prefs = Preferences()
    let power = Power()
    let usage = AIUsage()
    lazy var media = NowPlaying()
    let clocks = Clocks()
    let agents = Agents()
    lazy var devices = DeviceEvents(prefs: prefs)
    let updater = Updater()
    lazy var bongo = BongoCat(prefs: prefs)

    private lazy var notch = NotchController(prefs: prefs) { [unowned self] size, events in
        AnyView(NotchView(notch: size, events: events, openSettings: { [weak self] in self?.openSettings() })
            .environment(prefs).environment(media).environment(clocks).environment(power).environment(usage)
            .environment(agents).environment(devices).environment(updater))
    }
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ note: Notification) {
        NSApp.mainMenu = Self.mainMenu()

        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            if args.dropFirst(i + 2).first == "settings" { return snapshotSettings(to: args[i + 1]) }
            return snapshotNotch(to: args[i + 1])
        }

        power.start()
        usage.wanted = { [prefs] in prefs.has(.usageTab) || prefs.has(.limits) }
        usage.start()
        media.start()
        clocks.start()
        agents.start()
        devices.start()
        bongo.pace()
        AgentHooks.refresh(prefs)

        // Nothing to look at while the displays sleep, so the AI limits wait too.
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.usage.paused = true
            self?.devices.asleep = true
        }
        workspace.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.usage.paused = false
            self?.devices.asleep = false
        }

        notch.update()
        prefs.onLayoutChange = { [weak self] in
            self?.notch.update()
            self?.devices.paceCapsLock()
            self?.bongo.pace()
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.notch.update()
        }

        // No menu bar icon: Settings opens from the notch's gear, or by opening Notchy again while it runs.
        updater.start()
    }

    /// Opening Notchy again (from Finder, Spotlight or Launchpad) while it runs shows Settings, since there's no
    /// menu bar icon or window to come back to. A turned-off notch can be turned back on from there.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return false
    }

    @objc func openSettings() {
        // A waiting update is the likely reason to open Settings, and its button is on the first screen.
        if updater.state != .idle { prefs.settingsPage = nil }
        let window = settingsWindow ?? makeSettingsWindow()
        settingsWindow = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func makeSettingsWindow() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: SettingsView.size),
                              styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "Notchy"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(white: 0.055, alpha: 1)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SettingsView().environment(prefs).environment(updater).environment(usage))
        window.center()
        return window
    }

    /// Never shown, since Notchy has no Dock icon, but it gives the Settings window ⌘Q and ⌘W.
    private static func mainMenu() -> NSMenu {
        let app = NSMenu()
        app.addItem(withTitle: "Quit Notchy", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let menu = NSMenu()
        for submenu in [app, window] {
            let item = NSMenuItem()
            item.submenu = submenu
            menu.addItem(item)
        }
        return menu
    }

    /// Dev helper: draws Settings' home and each page in an offscreen window to `<path>-settings-<page>.png`, and exits.
    private func snapshotSettings(to path: String) {
        let pages: [(String, SettingsPage?)] = [("home", nil), ("activities", .activities)]
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: SettingsView.size), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = NSHostingView(rootView: SettingsView().environment(prefs).environment(updater).environment(usage))
        window.setFrameOrigin(NSPoint(x: -10_000, y: -10_000))
        window.orderFrontRegardless()
        func shoot(_ index: Int) {
            guard index < pages.count else { return NSApp.terminate(nil) }
            prefs.settingsPage = pages[index].1
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [self] in
                if let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                    view.cacheDisplay(in: view.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(path)-settings-\(pages[index].0).png"))
                }
                shoot(index + 1)
            }
        }
        shoot(0)
    }

    /// Dev helper: renders each state of the notch to `<path>-<state>.png` and exits. A made-up track stands in
    /// for what's really playing; the timer and agent sessions are live.
    private func snapshotNotch(to path: String) {
        power.start()
        usage.refresh()
        agents.start()
        media.preview(title: "Low Tide", artist: "The Dot Matrix", source: "Spotify", duration: 214, elapsed: 83,
                      artwork: DotArt(data: Self.sampleArtwork()))
        // Every tab on and a few made-up sessions, both put back once the images are saved. Three, since a fourth
        // would make the list scroll, and scroll views don't render here.
        let features = prefs.notchFeatures
        prefs.notchFeatures.formUnion([.clocks, .usageTab, .claudeCode, .codex])
        let samples: [(String, String, String?, String, String?)] = [
            ("claude", "notes", "Sync conflicts", "Stop", "Rewrote the sync script to retry on conflicts."),
            ("codex", "dotfiles", nil, "UserPromptSubmit", nil),
            ("claude", "api", "Rate limiter", "Notification", "Claude needs your permission to use Bash"),
        ]
        for (index, (agent, project, title, event, message)) in samples.enumerated() {
            var info = ["agent": agent, "session": "sample-\(index)", "event": event, "cwd": "/tmp/\(project)"]
            info["title"] = title
            info["message"] = message
            agents.receive(info)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [self] in
            let notch = CGSize(width: 200, height: 32)
            let window = NotchView.windowSize(notch)
            // Room under the open notch for its shadow.
            let tall = NotchView.openSize(notch, tall: true).height + 22
            let finished = NotchMessage(icon: Agent.claude.icon, title: "Claude finished", detail: "Timer redesign",
                                        body: "Added a notch-only mode and typed timer times.", tint: Theme.done,
                                        session: AgentSession(id: "a", agent: .claude, project: "notchy", title: "Timer redesign",
                                                              state: .done, since: Date(),
                                                              message: "Added a notch-only mode and typed timer times."))
            let waiting = NotchMessage(icon: Agent.claude.icon, title: "Claude needs you", detail: "notchy", alert: true,
                                       tint: Theme.attention,
                                       session: AgentSession(id: "b", agent: .claude, project: "notchy", state: .waiting, since: Date(),
                                                             message: "Claude needs your permission to use Bash"))
            let states: [(String, NotchView.Phase, NotchView.Tab, NotchMessage?, CGFloat)] = [
                ("closed", .closed, .music, nil, notch.height + 24),
                ("peek", .peek, .music, finished, notch.height + 90),
                ("peek-waiting", .peek, .music, waiting, notch.height + 90),
                ("peek-device", .peek, .music, NotchMessage(icon: .symbol("airpodspro"), title: "AirPods Pro", detail: "Connected",
                                                            device: true), notch.height + 70),
                ("peek-drive", .peek, .music, NotchMessage(icon: .symbol("externaldrive.fill"), title: "Backup", detail: "412 GB free",
                                                           device: true, button: ("Eject", {})), notch.height + 70),
                ("peek-battery", .peek, .music, NotchMessage(icon: .battery(level: 0.09, charging: false), title: "Battery low",
                                                             detail: "9% left", alert: true, device: true), notch.height + 70),
                ("peek-charging", .peek, .music, NotchMessage(icon: .battery(level: 0.64, charging: true), title: "Charging",
                                                              detail: "64%", device: true), notch.height + 70),
                ("peek-heat", .peek, .music, NotchMessage(icon: .symbol("thermometer.high"), title: "Running hot",
                                                          detail: "Slowing down to cool off", alert: true, device: true), notch.height + 70),
                ("peek-limit", .peek, .music, NotchMessage(icon: Agent.claude.icon, title: "Claude 5-hour limit", detail: "10% left",
                                                           alert: true, tab: .ai, device: true, meter: 0.1), notch.height + 70),
                ("peek-offline", .peek, .music, NotchMessage(icon: .symbol("wifi.slash"), title: "Offline", detail: "No network connection",
                                                             alert: true, device: true), notch.height + 70),
                ("peek-display", .peek, .music, NotchMessage(icon: .symbol("display"), title: "Studio Display", detail: "Connected",
                                                             device: true), notch.height + 70),
                ("peek-keyboard", .peek, .music, NotchMessage(icon: .symbol("keyboard"), title: "Magic Keyboard", detail: "Connected · 82%",
                                                              device: true), notch.height + 70),
                ("peek-unsafe", .peek, .music, NotchMessage(icon: .symbol("externaldrive.trianglebadge.exclamationmark"), title: "Backup",
                                                            detail: "Wasn't ejected properly", alert: true, device: true), notch.height + 70),
                ("peek-update", .peek, .music, NotchMessage(icon: .symbol("arrow.down.circle.fill"), title: "Notchy 0.1.2 is ready",
                                                            detail: "Restart to update", device: true, button: ("Restart", {})), notch.height + 70),
                ("music", .open, .music, nil, tall),
                ("timer", .open, .clocks, nil, tall),
                ("ai", .open, .ai, nil, tall),
                ("ring-timer", .closed, .music, nil, notch.height + 90),
                ("ring-alarm", .closed, .music, nil, notch.height + 90),
            ]
            for (name, phase, tab, message, height) in states {
                clocks.previewRinging(name == "ring-timer" ? .timer : name == "ring-alarm" ? .alarm : nil)
                let view = NotchView(notch: notch, phase: phase, tab: tab, message: message)
                    .frame(width: window.width, height: height, alignment: .top)
                    .environment(prefs).environment(media).environment(clocks).environment(power).environment(usage)
                    .environment(agents).environment(devices).environment(updater)
                    .background(LinearGradient(colors: [Color(white: 0.2), Color(white: 0.13)], startPoint: .top, endPoint: .bottom))
                let renderer = ImageRenderer(content: view)
                renderer.scale = 2
                if let tiff = renderer.nsImage?.tiffRepresentation,
                   let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                    try? png.write(to: URL(fileURLWithPath: "\(path)-\(name).png"))
                }
            }
            prefs.notchFeatures = features
            clocks.previewRinging(nil)
            agents.clear()
            NSApp.terminate(nil)
        }
    }

    /// Stand-in album art: a sunset of soft bands, so renders don't show anyone's real cover.
    private static func sampleArtwork() -> Data {
        let image = NSImage(size: NSSize(width: 96, height: 96), flipped: false) { rect in
            NSGradient(colors: [NSColor(red: 0.98, green: 0.45, blue: 0.3, alpha: 1), NSColor(red: 0.55, green: 0.2, blue: 0.55, alpha: 1),
                                NSColor(red: 0.12, green: 0.1, blue: 0.35, alpha: 1)])?.draw(in: rect, angle: 90)
            NSColor(red: 1, green: 0.8, blue: 0.4, alpha: 1).setFill()
            NSBezierPath(ovalIn: NSRect(x: 30, y: 30, width: 36, height: 36)).fill()
            NSColor(red: 0.1, green: 0.08, blue: 0.25, alpha: 1).setFill()
            NSBezierPath(rect: NSRect(x: 0, y: 0, width: 96, height: 34)).fill()
            return true
        }
        return image.tiffRepresentation ?? Data()
    }
}
