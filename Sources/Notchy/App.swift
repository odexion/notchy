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
    lazy var media = NowPlaying(prefs: prefs)
    let clocks = Clocks()
    let agents = Agents()
    lazy var devices = DeviceEvents(prefs: prefs)
    let updater = Updater()

    private lazy var notch = NotchController(prefs: prefs) { [unowned self] size, events in
        AnyView(NotchView(notch: size, events: events, openSettings: { [weak self] in self?.openSettings() })
            .environment(prefs).environment(media).environment(clocks).environment(power).environment(usage)
            .environment(agents).environment(devices))
    }
    private var statusItem: NSStatusItem!
    private let notchItem = NSMenuItem(title: "Show Notch", action: #selector(toggleNotch), keyEquivalent: "")
    private let updateItem = NSMenuItem(title: "", action: #selector(installUpdate), keyEquivalent: "")
    private let updateSeparator = NSMenuItem.separator()
    private let updateDot = NSView()
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ note: Notification) {
        registerFont()
        NSApp.mainMenu = Self.mainMenu()

        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            return snapshotNotch(to: args[i + 1])
        }

        power.start()
        usage.wanted = { [prefs] in prefs.has(.usageTab) || prefs.has(.limits) }
        usage.start()
        media.start()
        clocks.start()
        agents.start()
        devices.start()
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
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.notch.update()
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = .menuBarIcon
        if let button = statusItem.button {
            // An orange badge on the icon while an update is waiting.
            updateDot.wantsLayer = true
            updateDot.layer?.backgroundColor = NSColor(Theme.accent).cgColor
            updateDot.layer?.cornerRadius = 3
            updateDot.frame = NSRect(x: button.bounds.maxX - 9, y: button.isFlipped ? 3 : button.bounds.maxY - 9, width: 6, height: 6)
            updateDot.autoresizingMask = [.minXMargin, button.isFlipped ? .maxYMargin : .minYMargin]
            updateDot.isHidden = true
            button.addSubview(updateDot)
        }
        let menu = NSMenu()
        menu.autoenablesItems = false
        updateItem.target = self
        menu.addItem(updateItem)
        menu.addItem(updateSeparator)
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        notchItem.target = self
        menu.addItem(notchItem)
        menu.addItem(withTitle: "Refresh AI Usage", action: #selector(refreshUsage), keyEquivalent: "r").target = self
        menu.addItem(withTitle: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Notchy", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.delegate = self
        statusItem.menu = menu

        updater.onChange = { [weak self] in self?.showUpdateState() }
        showUpdateState()
        updater.start()
    }

    private func showUpdateState() {
        switch updater.state {
        case .idle:
            updateItem.isHidden = true
        case .available(let version):
            updateItem.isHidden = false
            updateItem.isEnabled = true
            updateItem.title = "Restart to Update to \(version)"
        case .installing:
            updateItem.isHidden = false
            updateItem.isEnabled = false
            updateItem.title = "Downloading Update…"
        }
        updateSeparator.isHidden = updateItem.isHidden
        updateDot.isHidden = updateItem.isHidden
    }

    @objc func installUpdate() { updater.install() }
    @objc func checkForUpdates() { updater.check(manual: true) }

    @objc func toggleNotch() { prefs.notch.toggle() }
    @objc func refreshUsage() { usage.refresh() }

    @objc func openSettings() {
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
        window.contentView = NSHostingView(rootView: SettingsView().environment(prefs))
        window.center()
        return window
    }

    /// Never shown, since Notchy lives in the menu bar, but it gives the Settings window ⌘Q and ⌘W.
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

    private func registerFont() {
        guard let url = Resource.url("Doto", "ttf") else { return }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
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
        let samples: [(String, String, String, String?)] = [
            ("claude", "notes", "Stop", "Rewrote the sync script to retry on conflicts."),
            ("codex", "dotfiles", "UserPromptSubmit", nil),
            ("claude", "api", "Notification", "Claude needs your permission to use Bash"),
        ]
        for (index, (agent, project, event, message)) in samples.enumerated() {
            var info = ["agent": agent, "session": "sample-\(index)", "event": event, "cwd": "/tmp/\(project)"]
            info["message"] = message
            agents.receive(info)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [self] in
            let notch = CGSize(width: 200, height: 32)
            let window = NotchView.windowSize(notch)
            // Room under the open notch for its shadow.
            let tall = NotchView.openSize(notch, tall: true).height + 22
            let finished = NotchMessage(icon: Agent.claude.icon, title: "Claude finished", detail: "notchy",
                                        body: "Added a notch-only mode and typed timer times.", tint: Theme.done,
                                        session: AgentSession(id: "a", agent: .claude, project: "notchy", state: .done, since: Date(),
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
                    .environment(agents).environment(devices)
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

extension AppDelegate: NSMenuDelegate {
    /// The notch can also be switched in Settings, so the checkmark is read fresh each time the menu opens.
    func menuNeedsUpdate(_ menu: NSMenu) {
        notchItem.state = prefs.notch ? .on : .off
    }
}

extension NSImage {
    /// A screen's top edge with the island hanging from it: a rounded outline and a filled pill at its center.
    static let menuBarIcon: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.setStroke()
            let screen = NSBezierPath(roundedRect: NSRect(x: 2, y: 3.5, width: 14, height: 11), xRadius: 2.5, yRadius: 2.5)
            screen.lineWidth = 1.5
            screen.stroke()
            NSColor.black.setFill()
            NSBezierPath(roundedRect: NSRect(x: 5.5, y: 10, width: 7, height: 3), xRadius: 1.5, yRadius: 1.5).fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Notchy"
        return image
    }()
}
