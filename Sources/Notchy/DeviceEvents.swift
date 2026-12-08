import AppKit
import CoreAudio
import CoreWLAN
import IOKit
import Network
import Observation

/// Something about the Mac's connections changed: a device, the network, a drive or a display.
struct DeviceEvent: Identifiable {
    let id = UUID()
    let date = Date()
    let feature: NotchFeature
    let symbol: String
    let title: String
    let detail: String
    var alert = false
    /// What clicking the card does, like opening a drive in Finder.
    var action: (() -> Void)?
    /// A button on the card, like Eject for a drive.
    var button: (title: String, action: () -> Void)?
}

/// Watches sound outputs, Bluetooth devices, the network, drives, displays and Caps Lock, and publishes each
/// change for the notch to show, like the Dynamic Island's system alerts. Everything comes from public APIs
/// that need no permission: Bluetooth headphones and speakers from Core Audio, Bluetooth keyboards, mice,
/// trackpads and controllers from the I/O Registry, so the Bluetooth framework and its prompt aren't needed.
@Observable
final class DeviceEvents {
    /// The newest change; the notch shows each one as it arrives.
    private(set) var latest: DeviceEvent?
    /// Caps Lock is on; the closed notch shows it beside the camera.
    private(set) var capsLock = false

    private let prefs: Preferences

    // Sound
    @ObservationIgnored private var output: AudioDeviceID = 0
    @ObservationIgnored private var bluetoothAudio: [AudioDeviceID: String] = [:]
    /// When each Bluetooth output connected, so switching to it right after isn't announced twice.
    @ObservationIgnored private var audioConnected: [AudioDeviceID: Date] = [:]
    @ObservationIgnored private var audioWork: DispatchWorkItem?
    // Bluetooth keyboards, mice, trackpads and controllers, by registry entry.
    @ObservationIgnored private var hidPort: IONotificationPortRef?
    @ObservationIgnored private var hidIterators: [io_iterator_t] = []
    @ObservationIgnored private var hidDevices: [UInt64: Device] = [:]
    /// A device with several HID interfaces matches once per interface; it's announced once.
    @ObservationIgnored private var announced: [String: Date] = [:]
    // Network
    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private var network: Network?
    @ObservationIgnored private var networkWork: DispatchWorkItem?
    // Drives, by mount path.
    @ObservationIgnored private var driveNames: [String: String] = [:]
    // External displays.
    @ObservationIgnored private var displays: [CGDirectDisplayID: String] = [:]
    @ObservationIgnored private var displayWork: DispatchWorkItem?
    // Caps Lock
    @ObservationIgnored private var capsTimer: Timer?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init(prefs: Preferences) {
        self.prefs = prefs
    }

    deinit {
        monitor.cancel()
        capsTimer?.invalidate()
        hidIterators.forEach { IOObjectRelease($0) }
        if let hidPort { IONotificationPortDestroy(hidPort) }
        observers.forEach { NotificationCenter.default.removeObserver($0); NSWorkspace.shared.notificationCenter.removeObserver($0) }
    }

    func start() {
        watchAudio()
        watchBluetoothInput()
        watchNetwork()
        watchDrives()
        watchDisplays()
        paceCapsLock()
    }

    /// The displays are off, so nothing beside the notch can be seen.
    var asleep = false { didSet { paceCapsLock() } }

    /// There's no notification for Caps Lock without Accessibility access, so it's read twice a second, but only
    /// while its light is switched on and the displays are awake.
    func paceCapsLock() {
        let wanted = prefs.has(.capsLock) && !asleep
        if wanted, capsTimer == nil {
            capsTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.checkCapsLock() }
            capsTimer?.tolerance = 0.25
        } else if !wanted, let timer = capsTimer {
            timer.invalidate()
            capsTimer = nil
            if capsLock { capsLock = false }
        }
    }

    private func post(_ event: DeviceEvent) {
        latest = event
    }

    // MARK: Sound

    private func watchAudio() {
        output = Self.defaultOutput()
        bluetoothAudio = Self.bluetoothOutputs()
        for selector in [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDevices] {
            var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                     mElement: kAudioObjectPropertyElementMain)
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in
                self?.audioChanged()
            }
        }
    }

    /// Devices come and go in bursts of notifications, so it looks once things have settled.
    private func audioChanged() {
        audioWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.compareAudio() }
        audioWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    private func compareAudio() {
        let outputs = Self.bluetoothOutputs()
        for (id, name) in outputs where bluetoothAudio[id] == nil {
            audioConnected[id] = Date()
            post(DeviceEvent(feature: .bluetooth, symbol: Self.audioSymbol(name: name, transport: kAudioDeviceTransportTypeBluetooth),
                             title: name, detail: "Connected"))
        }
        for (id, name) in bluetoothAudio where outputs[id] == nil {
            audioConnected[id] = nil
            post(DeviceEvent(feature: .bluetooth, symbol: Self.audioSymbol(name: name, transport: kAudioDeviceTransportTypeBluetooth),
                             title: name, detail: "Disconnected"))
        }
        bluetoothAudio = outputs

        let current = Self.defaultOutput()
        guard current != 0, current != output else { return }
        output = current
        // Headphones that just connected and took over the sound were announced already.
        if let connected = audioConnected[current], Date().timeIntervalSince(connected) < 5 { return }
        let name = Self.audioName(current) ?? "Sound output"
        post(DeviceEvent(feature: .audioOutput, symbol: Self.audioSymbol(name: name, transport: Self.transport(current)),
                         title: name, detail: "Sound output"))
    }

    /// A symbol for a sound output, from its name for AirPods and its connection otherwise.
    static func audioSymbol(name: String, transport: UInt32) -> String {
        let name = name.lowercased()
        if name.contains("airpods max") { return "airpodsmax" }
        if name.contains("airpods pro") { return "airpodspro" }
        if name.contains("airpods") { return "airpods" }
        switch transport {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "headphones"
        case kAudioDeviceTransportTypeBuiltIn: return name.contains("headphone") ? "headphones" : "laptopcomputer"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return "tv"
        case kAudioDeviceTransportTypeAirPlay: return "airplayaudio"
        case kAudioDeviceTransportTypeUSB: return "hifispeaker"
        default: return "speaker.wave.2.fill"
        }
    }

    private static func defaultOutput() -> AudioDeviceID {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id)
        return id
    }

    /// Bluetooth devices that can play sound, by ID. Headsets also show up as inputs; those are left out.
    private static func bluetoothOutputs() -> [AudioDeviceID: String] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr else { return [:] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids) == noErr else { return [:] }
        var outputs: [AudioDeviceID: String] = [:]
        for id in ids where [kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE].contains(transport(id)) && hasOutput(id) {
            outputs[id] = audioName(id)
        }
        return outputs
    }

    private static func transport(_ id: AudioDeviceID) -> UInt32 {
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyTransportType,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value)
        return value
    }

    private static func hasOutput(_ id: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams,
                                                 mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr && size > 0
    }

    private static func audioName(_ id: AudioDeviceID) -> String? {
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &name) == noErr else { return nil }
        return name?.takeRetainedValue() as String?
    }

    // MARK: Bluetooth keyboards, mice, trackpads and controllers

    struct Device {
        let name: String
        let symbol: String
        let battery: Int?
    }

    private func watchBluetoothInput() {
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        IONotificationPortSetDispatchQueue(port, .main)
        hidPort = port
        let context = Unmanaged.passUnretained(self).toOpaque()
        let matched: IOServiceMatchingCallback = { context, iterator in
            guard let context else { return }
            Unmanaged<DeviceEvents>.fromOpaque(context).takeUnretainedValue().hidChanged(iterator, connected: true)
        }
        let terminated: IOServiceMatchingCallback = { context, iterator in
            guard let context else { return }
            Unmanaged<DeviceEvents>.fromOpaque(context).takeUnretainedValue().hidChanged(iterator, connected: false)
        }
        for (type, callback, connected) in [(kIOFirstMatchNotification, matched, true), (kIOTerminatedNotification, terminated, false)] {
            var iterator: io_iterator_t = 0
            guard IOServiceAddMatchingNotification(port, type, IOServiceMatching("IOHIDDevice"), callback, context, &iterator) == KERN_SUCCESS
            else { continue }
            hidIterators.append(iterator)
            // Going through what's already there arms the notification; devices connected before launch stay quiet.
            hidChanged(iterator, connected: connected, announce: false)
        }
    }

    private func hidChanged(_ iterator: io_iterator_t, connected: Bool, announce: Bool = true) {
        var entry = IOIteratorNext(iterator)
        while entry != 0 {
            var id: UInt64 = 0
            IORegistryEntryGetRegistryEntryID(entry, &id)
            if connected {
                if let device = Self.bluetoothDevice(entry) {
                    hidDevices[id] = device
                    if announce { report(device, connected: true) }
                }
            } else if let device = hidDevices.removeValue(forKey: id), announce {
                report(device, connected: false)
            }
            IOObjectRelease(entry)
            entry = IOIteratorNext(iterator)
        }
    }

    private func report(_ device: Device, connected: Bool) {
        let key = device.name + (connected ? "+" : "-")
        if let last = announced[key], Date().timeIntervalSince(last) < 5 { return }
        announced[key] = Date()
        let detail = connected ? device.battery.map { "Connected · \($0)%" } ?? "Connected" : "Disconnected"
        post(DeviceEvent(feature: .bluetooth, symbol: device.symbol, title: device.name, detail: detail))
    }

    /// A Bluetooth keyboard, mouse, trackpad or controller; nil for anything else, like the built-in keyboard.
    private static func bluetoothDevice(_ entry: io_object_t) -> Device? {
        func property(_ key: String) -> Any? {
            IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        }
        guard let transport = property("Transport") as? String, transport.hasPrefix("Bluetooth"),
              let name = property("Product") as? String,
              let symbol = hidSymbol(page: property("PrimaryUsagePage") as? Int ?? 0, usage: property("PrimaryUsage") as? Int ?? 0,
                                     product: name)
        else { return nil }
        // Apple's keyboards, mice and trackpads report their charge; other devices usually don't.
        let battery = IORegistryEntrySearchCFProperty(entry, kIOServicePlane, "BatteryPercent" as CFString, kCFAllocatorDefault,
                                                      IOOptionBits(kIORegistryIterateRecursively)) as? Int
        return Device(name: name, symbol: symbol, battery: battery)
    }

    /// A symbol for a HID device from its usage; nil for the extra interfaces a device also has, like media keys.
    static func hidSymbol(page: Int, usage: Int, product: String) -> String? {
        if product.lowercased().contains("trackpad") { return "hand.point.up.left" }
        switch (page, usage) {
        case (1, 6): return "keyboard"
        case (1, 2): return "computermouse"
        case (1, 4), (1, 5): return "gamecontroller"
        case (0x0D, _): return "hand.point.up.left"
        default: return nil
        }
    }

    // MARK: Network

    enum Link: Equatable { case wifi, wired, other }

    struct Network: Equatable {
        var online: Bool
        var link: Link
    }

    struct NetworkChange: Equatable {
        let symbol: String
        let title: String
        let detail: String
        var alert = false
    }

    private func watchNetwork() {
        monitor.pathUpdateHandler = { [weak self] path in
            let link: Link = path.usesInterfaceType(.wifi) ? .wifi : path.usesInterfaceType(.wiredEthernet) ? .wired : .other
            let state = Network(online: path.status == .satisfied, link: link)
            DispatchQueue.main.async { self?.networkChanged(state) }
        }
        monitor.start(queue: DispatchQueue(label: "com.odexion.notchy.network", qos: .utility))
    }

    /// The first state is where things start. After that a change has to hold for two seconds, so a network
    /// that drops for a moment and comes back says nothing.
    private func networkChanged(_ state: Network) {
        guard let network else { return self.network = state }
        networkWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.network = state
            guard var change = Self.networkChange(from: network, to: state) else { return }
            if state.link == .wifi, state.online, let name = CWWiFiClient.shared().interface()?.ssid() {
                // macOS only gives the network's name to apps with Location access; without it the card says Wi-Fi.
                change = NetworkChange(symbol: change.symbol, title: name, detail: change.detail)
            }
            post(DeviceEvent(feature: .network, symbol: change.symbol, title: change.title, detail: change.detail, alert: change.alert))
        }
        networkWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    /// What to say when the network goes from one state to another; nil when nothing worth saying changed.
    static func networkChange(from old: Network, to new: Network) -> NetworkChange? {
        let symbol: String, name: String
        switch new.link {
        case .wifi: (symbol, name) = ("wifi", "Wi-Fi")
        case .wired: (symbol, name) = ("cable.connector.horizontal", "Ethernet")
        case .other: (symbol, name) = ("network", "Network")
        }
        switch (old.online, new.online) {
        case (true, false): return NetworkChange(symbol: "wifi.slash", title: "Offline", detail: "No network connection", alert: true)
        case (false, true): return NetworkChange(symbol: symbol, title: name, detail: "Back online")
        case (true, true) where old.link != new.link: return NetworkChange(symbol: symbol, title: name, detail: "Connected")
        default: return nil
        }
    }

    // MARK: Drives

    private func watchDrives() {
        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { [weak self] note in
            guard let url = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else { return }
            self?.mounted(url)
        })
        // A drive mounted before launch is named while it's still there to ask.
        observers.append(center.addObserver(forName: NSWorkspace.willUnmountNotification, object: nil, queue: .main) { [weak self] note in
            guard let url = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL, Self.isExternal(url) else { return }
            self?.driveNames[url.path] = Self.volumeName(url)
        })
        observers.append(center.addObserver(forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main) { [weak self] note in
            guard let url = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL,
                  let name = self?.driveNames.removeValue(forKey: url.path) else { return }
            self?.post(DeviceEvent(feature: .drives, symbol: "externaldrive", title: name, detail: "Ejected · safe to remove"))
        })
    }

    private func mounted(_ url: URL) {
        guard Self.isExternal(url) else { return }
        let name = Self.volumeName(url)
        driveNames[url.path] = name
        let free = (try? url.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity)
            .map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) + " free" }
        post(DeviceEvent(feature: .drives, symbol: "externaldrive.fill", title: name, detail: free ?? "Connected",
                         action: { NSWorkspace.shared.open(url) },
                         button: ("Eject", { [weak self] in self?.eject(url, name: name) })))
    }

    private func eject(_ url: URL, name: String) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                try NSWorkspace.shared.unmountAndEjectDevice(at: url)
            } catch {
                DispatchQueue.main.async {
                    self?.post(DeviceEvent(feature: .drives, symbol: "externaldrive.trianglebadge.exclamationmark", title: name,
                                           detail: "Couldn't eject: it's in use", alert: true))
                }
            }
        }
    }

    /// Drives you'd plug in or eject: browsable, and removable, ejectable or not internal. Disk images count too.
    private static func isExternal(_ url: URL) -> Bool {
        let keys: Set<URLResourceKey> = [.volumeIsBrowsableKey, .volumeIsInternalKey, .volumeIsRemovableKey,
                                         .volumeIsEjectableKey, .volumeIsRootFileSystemKey]
        guard let values = try? url.resourceValues(forKeys: keys), values.volumeIsBrowsable == true,
              values.volumeIsRootFileSystem != true else { return false }
        return values.volumeIsRemovable == true || values.volumeIsEjectable == true || values.volumeIsInternal == false
    }

    private static func volumeName(_ url: URL) -> String {
        (try? url.resourceValues(forKeys: [.volumeLocalizedNameKey]).volumeLocalizedName) ?? url.lastPathComponent
    }

    // MARK: Displays

    private func watchDisplays() {
        displays = Self.externalDisplays()
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                                object: nil, queue: .main) { [weak self] _ in
            // Screens change in a burst, and the notch rebuilds its panels for them; this waits until both settle.
            self?.displayWork?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.compareDisplays() }
            self?.displayWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
        })
    }

    private func compareDisplays() {
        let current = Self.externalDisplays()
        for (id, name) in current where displays[id] == nil {
            let mode = CGDisplayCopyDisplayMode(id)
            let detail = mode.map { "Connected · \($0.pixelWidth) × \($0.pixelHeight)" } ?? "Connected"
            post(DeviceEvent(feature: .displays, symbol: "display", title: name, detail: detail))
        }
        for (id, name) in displays where current[id] == nil {
            post(DeviceEvent(feature: .displays, symbol: "display", title: name, detail: "Disconnected"))
        }
        displays = current
    }

    /// External screens by display ID; the built-in one coming and going with the lid isn't news.
    private static func externalDisplays() -> [CGDirectDisplayID: String] {
        var result: [CGDirectDisplayID: String] = [:]
        for screen in NSScreen.screens {
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
                  CGDisplayIsBuiltin(id) == 0 else { continue }
            result[id] = screen.localizedName
        }
        return result
    }

    // MARK: Caps Lock

    private func checkCapsLock() {
        let on = prefs.has(.capsLock) && NSEvent.modifierFlags.contains(.capsLock)
        if on != capsLock { capsLock = on }
    }
}

extension DeviceEvents {
    /// Every symbol the cards can show, so a test can check they all exist.
    static let symbols = ["airpodsmax", "airpodspro", "airpods", "headphones", "laptopcomputer", "tv", "airplayaudio", "hifispeaker",
                          "speaker.wave.2.fill", "hand.point.up.left", "keyboard", "computermouse", "gamecontroller", "wifi",
                          "cable.connector.horizontal", "network", "wifi.slash", "externaldrive", "externaldrive.fill",
                          "externaldrive.trianglebadge.exclamationmark", "display", "capslock.fill"]
}
