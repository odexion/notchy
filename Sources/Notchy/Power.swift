import Foundation
import IOKit.ps
import Observation

struct BatteryInfo {
    var level: Double
    var charging: Bool
    var pluggedIn: Bool
    var minutesRemaining: Int?
}

/// The battery and the Mac's heat, for the notch's alerts. Nothing is sampled on a timer: macOS calls in when a
/// power source changes (plugging in, unplugging, each percent) and when the thermal state moves.
@Observable
final class Power {
    private(set) var battery: BatteryInfo?
    private(set) var thermal = ProcessInfo.processInfo.thermalState

    @ObservationIgnored private var source: CFRunLoopSource?
    @ObservationIgnored private var thermalObserver: NSObjectProtocol?

    deinit {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode) }
        if let thermalObserver { NotificationCenter.default.removeObserver(thermalObserver) }
    }

    func start() {
        guard source == nil else { return }
        battery = Self.readBattery()
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let power = Unmanaged<Power>.fromOpaque(context).takeUnretainedValue()
            power.battery = Power.readBattery()
        }, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
            self.source = source
        }
        thermalObserver = NotificationCenter.default.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification,
                                                                 object: nil, queue: .main) { [weak self] _ in
            self?.thermal = ProcessInfo.processInfo.thermalState
        }
    }

    private static func readBattery() -> BatteryInfo? {
        let blob = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let sources = IOPSCopyPowerSourcesList(blob).takeRetainedValue() as [CFTypeRef]
        for source in sources {
            guard let info = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  info["Type"] as? String == "InternalBattery",
                  let current = info["Current Capacity"] as? Int,
                  let capacity = info["Max Capacity"] as? Int, capacity > 0 else { continue }
            let charging = info["Is Charging"] as? Bool ?? false
            let minutes = info[charging ? "Time to Full Charge" : "Time to Empty"] as? Int
            return BatteryInfo(level: Double(current) / Double(capacity),
                               charging: charging,
                               pluggedIn: info["Power Source State"] as? String == "AC Power",
                               minutesRemaining: (minutes ?? -1) > 0 ? minutes : nil)
        }
        return nil
    }
}
