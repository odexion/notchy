import Darwin
import Foundation
import IOKit
import IOKit.ps
import Observation

struct BatteryInfo {
    var level: Double
    var charging: Bool
    var pluggedIn: Bool
    var minutesRemaining: Int?
}

/// Samples CPU, GPU, memory, disk, network, battery and thermals every two seconds while something shows them.
/// Otherwise it only keeps the battery and disk current for the notch's alerts, and stops while the displays sleep.
@Observable
final class SystemMonitor {
    static let historyLength = 20

    var cpu = 0.0
    var cpuHistory = Array(repeating: 0.0, count: historyLength)
    var gpu = 0.0
    var gpuHistory = Array(repeating: 0.0, count: historyLength)
    var memoryUsed: UInt64 = 0
    let memoryTotal = ProcessInfo.processInfo.physicalMemory
    var diskFree: Int64 = 0
    var diskTotal: Int64 = 0
    var download = 0.0
    var upload = 0.0
    var downloadHistory = Array(repeating: 0.0, count: historyLength)
    var uploadHistory = Array(repeating: 0.0, count: historyLength)
    var battery: BatteryInfo?
    var thermal = ProcessInfo.processInfo.thermalState
    var loadAverage = [0.0, 0.0, 0.0]
    let cores = ProcessInfo.processInfo.activeProcessorCount
    let bootDate = SystemMonitor.readBootDate()

    /// The sidebar is out and shows a live gauge. Set by the app.
    @ObservationIgnored var sidebarWatching = true { didSet { pace() } }
    @ObservationIgnored var displaysAsleep = false { didSet { pace() } }
    /// Views on screen that show live gauges, such as the notch's modules tab.
    @ObservationIgnored private var watchers = 0

    private static let liveInterval = 2.0
    private static let idleInterval = 60.0
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var live = false
    @ObservationIgnored private var tick = 0
    @ObservationIgnored private var previousCPU: (busy: Double, total: Double)?
    @ObservationIgnored private var previousNet: (at: Date, counters: [String: (rx: UInt32, tx: UInt32)])?
    /// The power-change source holds an unretained pointer to the monitor, so it must go before the monitor does.
    @ObservationIgnored private var powerSource: CFRunLoopSource?
    @ObservationIgnored private var thermalObserver: NSObjectProtocol?

    deinit {
        timer?.invalidate()
        if let powerSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), powerSource, .defaultMode) }
        if let thermalObserver { NotificationCenter.default.removeObserver(thermalObserver) }
    }

    func start() {
        watchPower()
        thermalObserver = NotificationCenter.default.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.thermal = ProcessInfo.processInfo.thermalState
        }
        pace()
    }

    /// How often it samples right now; nil while stopped.
    var interval: TimeInterval? { timer?.timeInterval }

    func watch() { watchers += 1; pace() }
    func unwatch() { watchers = max(watchers - 1, 0); pace() }

    /// Picks the sampling rate for what is on screen, and samples right away when gauges come back into view.
    private func pace() {
        guard !displaysAsleep else {
            timer?.invalidate()
            timer = nil
            return
        }
        let wanted = sidebarWatching || watchers > 0
        guard timer == nil || wanted != live else { return }
        live = wanted
        timer?.invalidate()
        // Rates and load measured across the pause would be averages over it, not what's happening now.
        previousCPU = nil
        previousNet = nil
        tick = 0
        sample()
        timer = Timer.scheduledTimer(withTimeInterval: live ? Self.liveInterval : Self.idleInterval, repeats: true) { [weak self] _ in
            self?.sample()
        }
        timer?.tolerance = live ? 0.2 : 10
    }

    /// Plugging in or unplugging updates the battery right away instead of at the next slow sample.
    private func watchPower() {
        guard powerSource == nil else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let monitor = Unmanaged<SystemMonitor>.fromOpaque(context).takeUnretainedValue()
            monitor.battery = monitor.sampleBattery()
        }, context)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        powerSource = source
    }

    private func sample() {
        defer { tick += 1 }
        thermal = ProcessInfo.processInfo.thermalState
        guard live else {
            sampleDisk()
            battery = sampleBattery()
            return
        }
        if let value = sampleCPU() { cpu = value; push(value, to: &cpuHistory) }
        if let value = sampleGPU() { gpu = value; push(value, to: &gpuHistory) }
        memoryUsed = sampleMemory()
        sampleNetwork()
        if tick % 15 == 0 {
            sampleDisk()
            battery = sampleBattery()
        }
        getloadavg(&loadAverage, 3)
    }

    private func push(_ value: Double, to history: inout [Double]) {
        history.removeFirst()
        history.append(value)
    }

    // MARK: CPU

    private func sampleCPU() -> Double? {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount) == KERN_SUCCESS,
              let info else { return nil }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info),
                          vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride))
        }

        var busy = 0.0, total = 0.0
        for core in 0..<Int(count) {
            let ticks = { (state: Int32) in Double(UInt32(bitPattern: info[core * Int(CPU_STATE_MAX) + Int(state)])) }
            let used = ticks(CPU_STATE_USER) + ticks(CPU_STATE_SYSTEM) + ticks(CPU_STATE_NICE)
            busy += used
            total += used + ticks(CPU_STATE_IDLE)
        }
        defer { previousCPU = (busy, total) }
        guard let previous = previousCPU, total > previous.total else { return nil }
        return min(max((busy - previous.busy) / (total - previous.total), 0), 1)
    }

    // MARK: GPU

    private func sampleGPU() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS
        else { return nil }
        defer { IOObjectRelease(iterator) }

        var result: Double?
        var entry = IOIteratorNext(iterator)
        while entry != 0 {
            if let stats = IORegistryEntryCreateCFProperty(entry, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any],
               let utilization = stats["Device Utilization %"] as? Int {
                result = max(result ?? 0, Double(utilization) / 100)
            }
            IOObjectRelease(entry)
            entry = IOIteratorNext(iterator)
        }
        return result
    }

    // MARK: Memory

    /// Matches Activity Monitor's "Memory Used": app memory + wired + compressed.
    private func sampleMemory() -> UInt64 {
        var stats = vm_statistics64()
        var size = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let status = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &size)
            }
        }
        guard status == KERN_SUCCESS else { return memoryUsed }
        let pages = UInt64(stats.internal_page_count) - UInt64(stats.purgeable_count)
            + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)
        return pages * UInt64(vm_kernel_page_size)
    }

    // MARK: Disk

    private func sampleDisk() {
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys) else { return }
        diskTotal = Int64(values.volumeTotalCapacity ?? 0)
        diskFree = values.volumeAvailableCapacityForImportantUsage ?? 0
    }

    // MARK: Network

    /// Sums physical (en*) interfaces. Counters are 32-bit, so deltas use wrapping subtraction.
    private func sampleNetwork() {
        var addresses: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addresses) == 0, let first = addresses else { return }
        defer { freeifaddrs(addresses) }

        var rx: UInt64 = 0, tx: UInt64 = 0
        var current: [String: (rx: UInt32, tx: UInt32)] = [:]
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let entry = pointer.pointee
            guard entry.ifa_addr?.pointee.sa_family == UInt8(AF_LINK),
                  entry.ifa_flags & UInt32(IFF_UP) != 0,
                  let data = entry.ifa_data?.assumingMemoryBound(to: if_data.self).pointee else { continue }
            let name = String(cString: entry.ifa_name)
            guard name.hasPrefix("en") else { continue }
            current[name] = (data.ifi_ibytes, data.ifi_obytes)
            if let previous = previousNet?.counters[name] {
                rx += UInt64(data.ifi_ibytes &- previous.rx)
                tx += UInt64(data.ifi_obytes &- previous.tx)
            }
        }
        let now = Date()
        defer { previousNet = (now, current) }
        guard let previous = previousNet else { return }
        let seconds = now.timeIntervalSince(previous.at)
        guard seconds > 0.5 else { return }

        download = Double(rx) / seconds
        upload = Double(tx) / seconds
        push(download, to: &downloadHistory)
        push(upload, to: &uploadHistory)
    }

    // MARK: Battery

    private func sampleBattery() -> BatteryInfo? {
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

    // MARK: Uptime

    private static func readBootDate() -> Date {
        var mib = [CTL_KERN, KERN_BOOTTIME]
        var time = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctl(&mib, 2, &time, &size, nil, 0) == 0 else {
            return Date(timeIntervalSinceNow: -ProcessInfo.processInfo.systemUptime)
        }
        return Date(timeIntervalSince1970: Double(time.tv_sec))
    }
}
