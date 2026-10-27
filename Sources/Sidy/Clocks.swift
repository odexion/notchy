import AppKit
import Observation
import UserNotifications

/// A countdown timer and a daily alarm. Both ring with a looping sound and a notification until stopped.
@Observable
final class Clocks {
    enum Ringing { case timer, alarm }
    /// A time being typed in, so the card or notch showing it stays open.
    enum Field { case timer, alarm }

    // Timer: `duration` is the length it starts from. While running `timerEnd` is set; while paused `pausedLeft` is.
    var duration: TimeInterval { didSet { defaults.set(duration, forKey: "timer.duration") } }
    private(set) var timerEnd: Date? { didSet { defaults.set(timerEnd, forKey: "timer.end"); reschedule() } }
    private(set) var pausedLeft: TimeInterval? { didSet { defaults.set(pausedLeft, forKey: "timer.paused") } }

    // Alarm: rings every day at hour:minute while on.
    var alarmHour: Int { didSet { defaults.set(alarmHour, forKey: "alarm.hour"); schedule() } }
    var alarmMinute: Int { didSet { defaults.set(alarmMinute, forKey: "alarm.minute"); schedule() } }
    var alarmOn: Bool { didSet { defaults.set(alarmOn, forKey: "alarm.on"); schedule() } }
    private(set) var alarmNext: Date? { didSet { reschedule() } }

    private(set) var ringing: Ringing?
    var editing: Field?
    /// Advances every second while the timer runs so its countdown redraws, otherwise once a minute.
    private(set) var now = Date()

    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private var ticker: Timer?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var sound: NSSound?
    @ObservationIgnored private var silence: DispatchWorkItem?

    static let presets: [TimeInterval] = [60, 5 * 60, 15 * 60, 25 * 60]

    init() {
        duration = defaults.object(forKey: "timer.duration") as? TimeInterval ?? 5 * 60
        timerEnd = defaults.object(forKey: "timer.end") as? Date
        pausedLeft = defaults.object(forKey: "timer.paused") as? TimeInterval
        alarmHour = defaults.object(forKey: "alarm.hour") as? Int ?? 7
        alarmMinute = defaults.object(forKey: "alarm.minute") as? Int ?? 30
        alarmOn = defaults.bool(forKey: "alarm.on")
        schedule()
    }

    func start() {
        started = true
        // Timers don't count time asleep, so the next tick could come up to a minute late after waking.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.tick()
        }
        tick()
    }

    /// Sets one tick for the next moment anything shown changes: the next second while the timer runs,
    /// else the next whole minute, or the alarm if that comes first.
    private func reschedule() {
        guard started else { return }
        ticker?.invalidate()
        let date = Date()
        var next = timerEnd != nil
            ? date.addingTimeInterval(1)
            : Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60 + 60)
        if let alarmNext, alarmNext < next { next = max(alarmNext, date) }
        let timer = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in self?.tick() }
        timer.tolerance = timerEnd != nil ? 0.1 : 0.5
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    // MARK: Timer

    var timerRunning: Bool { timerEnd != nil }
    var timerActive: Bool { timerEnd != nil || pausedLeft != nil }

    var timeLeft: TimeInterval {
        if let timerEnd { return max(0, timerEnd.timeIntervalSince(now)) }
        return pausedLeft ?? duration
    }

    func startTimer() {
        askPermission()
        now = Date()
        timerEnd = now.addingTimeInterval(pausedLeft ?? duration)
        pausedLeft = nil
    }

    func pauseTimer() {
        now = Date()
        pausedLeft = timeLeft
        timerEnd = nil
    }

    func resetTimer() {
        timerEnd = nil
        pausedLeft = nil
        if ringing == .timer { stop() }
    }

    func addTime(_ seconds: TimeInterval) {
        if let end = timerEnd { timerEnd = end.addingTimeInterval(seconds) }
        else if let left = pausedLeft { pausedLeft = left + seconds }
        else { duration = min(duration + seconds, 24 * 3600) }
    }

    // MARK: Alarm

    var alarmTime: String { String(format: "%02d:%02d", alarmHour, alarmMinute) }

    /// Sets the timer's length from typed text: "25" is 25 minutes, "1:30" a minute and a half,
    /// "1:05:00" an hour and five minutes. Returns false for anything else.
    @discardableResult
    func setDuration(_ text: String) -> Bool {
        let parts = text.trimmingCharacters(in: .whitespaces).lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: "m")).split(separator: ":", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        guard !numbers.isEmpty, numbers.count == parts.count, numbers.count <= 3, numbers.allSatisfy({ $0 >= 0 }) else { return false }
        let seconds: Int
        switch numbers.count {
        case 1: seconds = numbers[0] * 60
        case 2: seconds = numbers[0] * 60 + numbers[1]
        default: seconds = numbers[0] * 3600 + numbers[1] * 60 + numbers[2]
        }
        guard seconds > 0, seconds <= 24 * 3600 else { return false }
        duration = TimeInterval(seconds)
        return true
    }

    /// Sets and turns on the alarm from typed text: "7:45", "745", "0745", "19" or "7:45 pm".
    /// Returns false for anything that isn't a time of day.
    @discardableResult
    func setAlarm(_ text: String) -> Bool {
        var text = text.lowercased().replacingOccurrences(of: " ", with: "")
        let pm = text.hasSuffix("pm"), am = text.hasSuffix("am")
        if pm || am { text.removeLast(2) }
        var hour: Int, minute: Int
        if text.contains(":") || text.contains(".") {
            let parts = text.split(whereSeparator: { $0 == ":" || $0 == "." }).map(String.init)
            guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]) else { return false }
            (hour, minute) = (h, m)
        } else {
            guard let number = Int(text), text.allSatisfy(\.isNumber) else { return false }
            switch text.count {
            case 1, 2: (hour, minute) = (number, 0)
            case 3, 4: (hour, minute) = (number / 100, number % 100)
            default: return false
            }
        }
        if pm || am {
            guard (1...12).contains(hour) else { return false }
            hour = hour % 12 + (pm ? 12 : 0)
        }
        guard (0..<24).contains(hour), (0..<60).contains(minute) else { return false }
        alarmHour = hour
        alarmMinute = minute
        if !alarmOn { alarmOn = true }
        askPermission()
        return true
    }

    func stepAlarm(hours: Int = 0, minutes: Int = 0) {
        let total = ((alarmHour * 60 + alarmMinute + hours * 60 + minutes) % 1440 + 1440) % 1440
        alarmHour = total / 60
        alarmMinute = total % 60
        if !alarmOn { alarmOn = true }
        askPermission()
    }

    func snooze() {
        stop()
        alarmNext = Date().addingTimeInterval(5 * 60)
    }

    private func schedule() {
        alarmNext = alarmOn
            ? Calendar.current.nextDate(after: Date(), matching: DateComponents(hour: alarmHour, minute: alarmMinute, second: 0), matchingPolicy: .nextTime)
            : nil
    }

    // MARK: Ringing

    func isRinging(_ module: Module) -> Bool {
        switch (ringing, module) {
        case (.timer, .timer), (.alarm, .alarm): true
        default: false
        }
    }

    func stop() {
        ringing = nil
        sound?.stop()
        sound = nil
        silence?.cancel()
    }

    private func tick() {
        now = Date()
        if let timerEnd, now >= timerEnd {
            self.timerEnd = nil
            ring(.timer, "Timer done", Format.clock(duration) + " is up")
        }
        if let alarmNext, now >= alarmNext {
            // After a long sleep a stale alarm is skipped rather than going off hours late.
            let late = now.timeIntervalSince(alarmNext) > 10 * 60
            schedule()
            if !late { ring(.alarm, "Alarm", alarmTime) }
        }
        reschedule()
    }

    private func ring(_ kind: Ringing, _ title: String, _ body: String) {
        stop()
        ringing = kind
        sound = NSSound(named: "Glass")
        sound?.loops = true
        sound?.play()
        // Nobody around: go quiet after a minute, but keep the tile lit until it's stopped.
        let work = DispatchWorkItem { [weak self] in self?.sound?.stop() }
        silence = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 60, execute: work)

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "sidy.\(kind)", content: content, trigger: nil))
    }

    private func askPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { _, _ in }
    }
}
