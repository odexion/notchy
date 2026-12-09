import Foundation
import Observation

enum Icon {
    case symbol(String)
    case asset(String)   // SVG in Resources
    /// A battery filled to `level` (0…1), with a bolt while charging.
    case battery(level: Double, charging: Bool)
}

/// The page Settings opens on.
enum SettingsPage: CaseIterable {
    case notch, tabs, gestures, activities, agents, general

    static let notchPages: [SettingsPage] = [.notch, .tabs, .gestures, .activities, .agents]

    var title: String {
        switch self {
        case .notch: "Behavior"
        case .tabs: "Tabs"
        case .gestures: "Gestures"
        case .activities: "Activities"
        case .agents: "AI agents"
        case .general: "General"
        }
    }

    var subtitle: String {
        switch self {
        case .notch: "Where the notch shows up and how it opens"
        case .tabs: "The pages of the open notch"
        case .gestures: "Two fingers on the notch"
        case .activities: "What drops down from the notch on its own"
        case .agents: "Claude Code and Codex sessions in the notch"
        case .general: "Notchy itself"
        }
    }

    /// The card's name on Settings' home, in two short lines.
    var cardTitle: String {
        switch self {
        case .notch: "Opening &\nDisplay"
        case .tabs: "Notch\nTabs"
        case .gestures: "Trackpad\nGestures"
        case .activities: "Live\nActivities"
        case .agents: "AI\nAgents"
        case .general: "General &\nUpdates"
        }
    }

    var cardSubtitle: String {
        switch self {
        case .notch: "Where it shows, how it opens"
        case .tabs: "Pages beside the camera"
        case .gestures: "Two fingers on the notch"
        case .activities: "What drops down on its own"
        case .agents: "Claude Code and Codex"
        case .general: "Updates, login and quit"
        }
    }

    var index: String { String(format: "%03d", (Self.allCases.firstIndex(of: self) ?? 0) + 1) }

    var stipple: Stipple.Shape {
        switch self {
        case .notch: .island
        case .tabs: .stack
        case .gestures: .swipe
        case .activities: .ripple
        case .agents: .burst
        case .general: .spiral
        }
    }

    /// The switches a page holds, for the count on its card.
    var features: [NotchFeature] {
        switch self {
        case .notch: NotchFeature.behavior
        case .tabs: NotchFeature.tabs
        case .gestures: NotchFeature.gestures
        case .activities: NotchFeature.musicAndClocks + NotchFeature.system + NotchFeature.devices + [.limits]
        case .agents: NotchFeature.agents
        case .general: []
        }
    }

    var icon: String {
        switch self {
        case .notch: "cursorarrow.motionlines"
        case .tabs: "rectangle.split.3x1"
        case .gestures: "hand.draw"
        case .activities: "bell"
        case .agents: "sparkles"
        case .general: "gearshape"
        }
    }
}

/// Which displays get a notch panel.
enum NotchDisplay: String, CaseIterable {
    case notched, main, all
}

/// Parts of the notch that can be switched on and off in Settings → Notch.
enum NotchFeature: String, CaseIterable {
    case hover, haptics, hideInFullScreen
    case swipeTracks, swipeOpen, scrollVolume
    case trackPeek, clocks, battery, limits, heat, usageTab
    case claudeCode, codex
    case countdown, ringing, lowBattery
    case audioOutput, bluetooth, network, drives, displays, capsLock
    case bongoCat

    /// Off until turned on in Settings. The agents' hooks edit their settings files, so they wait to be asked;
    /// the AI tab is an extra beyond the music the notch is for.
    static let optIn: Set<NotchFeature> = [.scrollVolume, .claudeCode, .codex, .usageTab, .bongoCat]

    static let behavior: [NotchFeature] = [.hover, .haptics, .hideInFullScreen]
    static let gestures: [NotchFeature] = [.swipeTracks, .swipeOpen, .scrollVolume]
    /// The open notch's tabs beside the music player, which is always there.
    static let tabs: [NotchFeature] = [.clocks, .usageTab]
    static let musicAndClocks: [NotchFeature] = [.trackPeek, .countdown, .ringing]
    static let system: [NotchFeature] = [.battery, .lowBattery, .heat]
    static let devices: [NotchFeature] = [.audioOutput, .bluetooth, .network, .drives, .displays, .capsLock]
    static let agents: [NotchFeature] = [.claudeCode, .codex]

    /// Alerts split off an older switch; on a Mac that already had that switch, they start the way it was.
    static let splitFrom: [NotchFeature: NotchFeature] = [.countdown: .clocks, .ringing: .clocks, .lowBattery: .battery]

    var title: String {
        switch self {
        case .hover: "Open on hover"
        case .haptics: "Haptic feedback"
        case .hideInFullScreen: "Hide in full screen"
        case .swipeTracks: "Swipe to change tracks"
        case .swipeOpen: "Swipe down to open"
        case .scrollVolume: "Scroll for volume"
        case .trackPeek: "Show new tracks"
        case .clocks: "Timer & alarm"
        case .countdown: "Timer countdown"
        case .ringing: "Timer & alarm ringing"
        case .battery: "Charging"
        case .lowBattery: "Low battery"
        case .limits: "AI limit warnings"
        case .heat: "Heat warnings"
        case .usageTab: "AI tab"
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        case .audioOutput: "Sound output"
        case .bluetooth: "Bluetooth devices"
        case .network: "Network"
        case .drives: "Drives"
        case .displays: "Displays"
        case .capsLock: "Caps Lock"
        case .bongoCat: "Bongo Cat"
        }
    }

    /// Shown as a tooltip on the setting.
    var detail: String {
        switch self {
        case .hover: "Off: click the notch to open it"
        case .haptics: "A light tap on the trackpad for swipes, scrolling the timer, an agent's card arriving and a timer going off"
        case .hideInFullScreen: "Tucks the notch away while an app is full screen"
        case .swipeTracks: "Two-finger swipe left for the next track, right for the previous one, on the closed notch or the music tab"
        case .swipeOpen: "Two-finger swipe down on the notch opens it, up closes it"
        case .scrollVolume: "Two-finger scroll up and down on the music tab changes the volume"
        case .trackPeek: "The title peeks out under the notch when the track changes"
        case .clocks: "A tab with the timer and alarm controls"
        case .countdown: "The time left beside the notch while a timer runs"
        case .ringing: "Drops down with Stop when a timer or alarm goes off"
        case .battery: "Plugging in and unplugging"
        case .lowBattery: "When the battery drops under 20% and again under 10%"
        case .limits: "When a Claude or Codex limit drops under 20% or 10%"
        case .heat: "When the Mac starts running hot"
        case .usageTab: "Your agent sessions in the open notch, or your Claude and Codex limits when none are running"
        case .claudeCode: "Tells you when Claude Code finishes or needs you. Adds Notchy's hooks to ~/.claude/settings.json"
        case .codex: "Tells you when Codex finishes. Adds Notchy's hooks to ~/.codex/hooks.json"
        case .audioOutput: "When the sound switches to other speakers or headphones"
        case .bluetooth: "When headphones, a keyboard, a mouse, a trackpad or a controller connects or disconnects"
        case .network: "When the Mac goes offline, comes back, or moves between Wi-Fi and Ethernet"
        case .drives: "When a drive is plugged in, with a button to eject it, and when it's safe to remove"
        case .displays: "When an external display connects or disconnects"
        case .capsLock: "A green light beside the notch while Caps Lock is on"
        case .bongoCat: "A cat in the menu bar drums along while you type. Needs Input Monitoring; it only sees that a key went down, not which"
        }
    }
}

@Observable
final class Preferences {
    private let defaults = UserDefaults.standard

    var notchDisplay: NotchDisplay { didSet { defaults.set(notchDisplay.rawValue, forKey: "notch.display"); onLayoutChange?() } }
    var notchFeatures: Set<NotchFeature> {
        didSet { defaults.set(notchFeatures.map(\.rawValue), forKey: "notch.features"); onLayoutChange?() }
    }

    /// Not saved: Settings shows whichever page was last asked for, or its home of cards when nil.
    var settingsPage: SettingsPage?

    @ObservationIgnored var onLayoutChange: (() -> Void)?

    init() {
        defaults.removeObject(forKey: "notch")  // The old switch that hid the notch; quitting does that now.
        notchDisplay = NotchDisplay(rawValue: defaults.string(forKey: "notch.display") ?? "") ?? .notched
        // Features this Mac hasn't seen yet start with their default.
        let seen = Set((defaults.stringArray(forKey: "notch.seen") ?? []).compactMap(NotchFeature.init))
        let enabled = Set((defaults.stringArray(forKey: "notch.features") ?? []).compactMap(NotchFeature.init))
        notchFeatures = enabled.union(NotchFeature.allCases.filter { feature in
            guard !seen.contains(feature) else { return false }
            if let parent = NotchFeature.splitFrom[feature], seen.contains(parent) { return enabled.contains(parent) }
            return !NotchFeature.optIn.contains(feature)
        })
        defaults.set(NotchFeature.allCases.map(\.rawValue), forKey: "notch.seen")
        defaults.set(notchFeatures.map(\.rawValue), forKey: "notch.features")
    }

    func has(_ feature: NotchFeature) -> Bool { notchFeatures.contains(feature) }

    func toggle(_ feature: NotchFeature) {
        if notchFeatures.contains(feature) { notchFeatures.remove(feature) } else { notchFeatures.insert(feature) }
    }
}
