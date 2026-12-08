import AppKit
import Observation
import UserNotifications

/// A timer length worth offering again, with the name it was given, if any.
struct TimerPreset: Codable, Hashable {
    var seconds: TimeInterval
    var label: String?

    /// "5M", "1H30" or "TEA 3M", for a chip.
    var title: String { ((label.map { $0 + " " }) ?? "") + Format.span(seconds) }
}

/// A countdown timer and a daily alarm. Both ring with a looping sound and a notification until stopped.
@Observable
final class Clocks {
    enum Ringing { case timer, alarm }
    /// A time being typed in, so the card or notch showing it stays open.
    enum Field { case timer, alarm }

    // Timer: `duration` is the length it starts from. While running `timerEnd` is set; while paused `pausedLeft` is.
    var duration: TimeInterval { didSet { defaults.set(duration, forKey: "timer.duration") } }
    /// What the timer is for, like "Tea", from typing "tea 3m".
    var label: String? { didSet { defaults.set(label, forKey: "timer.label") } }
    /// The last few lengths started, in place of fixed presets.
    private(set) var recents: [TimerPreset] {
        didSet { defaults.set(try? JSONEncoder().encode(recents), forKey: "timer.recents") }
    }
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

    /// What the recents start as, before any timer has run.
    static let presets: [TimerPreset] = [5, 10, 25, 45].map { TimerPreset(seconds: TimeInterval($0 * 60)) }
    static let recentCount = 4

    init() {
        duration = defaults.object(forKey: "timer.duration") as? TimeInterval ?? 5 * 60
        label = defaults.string(forKey: "timer.label")
        recents = defaults.data(forKey: "timer.recents").flatMap { try? JSONDecoder().decode([TimerPreset].self, from: $0) }
            ?? Self.presets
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
        // A fresh start, not a resume, goes to the front of the recents.
        if pausedLeft == nil { remember(TimerPreset(seconds: duration, label: label)) }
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

    /// Starts the same timer again after it rang.
    func repeatTimer() {
        stop()
        startTimer()
    }

    /// Gives a ringing timer a little more time.
    func extendTimer(_ seconds: TimeInterval) {
        stop()
        now = Date()
        timerEnd = now.addingTimeInterval(seconds)
    }

    /// Picks a recent length and its name.
    func choose(_ preset: TimerPreset) {
        duration = preset.seconds
        label = preset.label
    }

    /// Turns the length like a dial, in steps that grow with it: minutes up to 10, then fives, then quarter hours.
    func dial(_ steps: Int) {
        guard !timerActive, steps != 0 else { return }
        duration = Self.dialed(duration, steps: steps)
    }

    /// A length moved by scroll steps: a minute a step up to 10 minutes, five up to an hour, fifteen beyond,
    /// kept between a minute and a day.
    static func dialed(_ start: TimeInterval, steps: Int) -> TimeInterval {
        var value = start
        for _ in 0..<abs(steps) {
            let up = steps > 0
            let step: TimeInterval = (up ? value < 600 : value <= 600) ? 60 : (up ? value < 3600 : value <= 3600) ? 300 : 900
            value = min(max(value + (up ? step : -step), 60), 24 * 3600)
        }
        return value
    }

    private func remember(_ preset: TimerPreset) {
        recents = Array(([preset] + recents.filter { $0 != preset }).prefix(Self.recentCount))
    }

    func addTime(_ seconds: TimeInterval) {
        if let end = timerEnd { timerEnd = end.addingTimeInterval(seconds) }
        else if let left = pausedLeft { pausedLeft = left + seconds }
        else { duration = min(duration + seconds, 24 * 3600) }
    }

    // MARK: Alarm

    var alarmTime: String { String(format: "%02d:%02d", alarmHour, alarmMinute) }

    /// Sets the timer's length, and its name, from typed text: "25" is 25 minutes, "1:30" a minute and a half,
    /// "1h30" an hour and a half, "tea 3m" three minutes named Tea. Returns false when there's no length in it.
    @discardableResult
    func setDuration(_ text: String) -> Bool {
        guard let parsed = Self.parseTimer(text) else { return false }
        duration = TimeInterval(parsed.seconds)
        label = parsed.label
        return true
    }

    /// The length in seconds and the words around it, which name the timer.
    static func parseTimer(_ text: String) -> (seconds: Int, label: String?)? {
        var seconds = 0, found = false
        var words: [Substring] = []
        for token in text.split(whereSeparator: \.isWhitespace) {
            if let value = span(token.lowercased()) {
                seconds += value
                found = true
            } else {
                words.append(token)
            }
        }
        guard found, seconds > 0, seconds <= 24 * 3600 else { return nil }
        let label = words.joined(separator: " ")
        return (seconds, label.isEmpty ? nil : label.prefix(1).uppercased() + label.dropFirst())
    }

    /// One token of a length: "25" (minutes), "1:30", "1:05:00", "3m", "45s", "2h", "1h30", "90min".
    private static func span(_ token: String) -> Int? {
        if token.contains(":") {
            let parts = token.split(separator: ":", omittingEmptySubsequences: false).map { Int($0) }
            guard (2...3).contains(parts.count), parts.allSatisfy({ ($0 ?? -1) >= 0 }) else { return nil }
            let n = parts.compactMap { $0 }
            return n.count == 2 ? n[0] * 60 + n[1] : n[0] * 3600 + n[1] * 60 + n[2]
        }
        let units: [String: Int] = ["h": 3600, "hr": 3600, "hrs": 3600, "hour": 3600, "hours": 3600,
                                    "m": 60, "min": 60, "mins": 60, "minute": 60, "minutes": 60,
                                    "s": 1, "sec": 1, "secs": 1, "second": 1, "seconds": 1]
        var total = 0, number = "", unit = "", last: Int?
        func flush() -> Bool {
            guard let value = Int(number) else { return false }
            // A bare number counts as minutes, or as the next unit down after one: "1h30" is 90 minutes.
            let scale = unit.isEmpty ? (last == 3600 ? 60 : last == 60 ? 1 : 60) : units[unit]
            guard let scale else { return false }
            total += value * scale
            last = scale
            number = ""
            unit = ""
            return true
        }
        for character in token {
            if character.isNumber {
                if !unit.isEmpty { guard flush() else { return nil } }
                number.append(character)
            } else if character.isLetter, !number.isEmpty {
                unit.append(character)
            } else {
                return nil
            }
        }
        guard !number.isEmpty, flush() else { return nil }
        return total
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

    /// Dev helper for snapshots: shows a timer or the alarm as ringing, without the sound.
    func previewRinging(_ kind: Ringing?) { ringing = kind }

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
            ring(.timer, "\(label ?? "Timer") done", Format.clock(duration) + " is up")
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
