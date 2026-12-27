// What the two test shifts have to tell: how late each alert came, when iOS put the app to sleep, how much battery it took.
// Cities and times only. Stays on the device unless you share it.
import UIKit

struct Journal: Codable {
    struct Line: Codable, Identifiable { var id = UUID(); var at = Date(); var text: String }
    var started: Date?
    var ended: Date?
    var batteryStart: Double?
    var batteryNow: Double?
    var charged = false
    var checks = 0
    var longestGap = 0.0
    var asleep = 0.0
    var bytes: Int64 = 0
    var delays: [Double] = []
    var lines: [Line] = []

    private static var file: URL { URL.documentsDirectory.appending(path: "journal.json") }
    static func load() -> Journal {
        guard let data = try? Data(contentsOf: file), let out = try? JSONDecoder().decode(Journal.self, from: data) else { return Journal() }
        return out
    }
    func save() { if let data = try? JSONEncoder().encode(self) { try? data.write(to: Journal.file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) } }

    mutating func add(_ text: String) {
        lines.append(Line(text: text))
        if lines.count > 400 { lines.removeFirst(lines.count - 400) }
        save()
    }

    @MainActor mutating func begin() {
        self = Journal()
        started = Date()
        batteryStart = Journal.level
        batteryNow = batteryStart
        add("Shift started")
    }

    @MainActor mutating func check(gap: Double?) {
        checks += 1
        bytes += Meter.shared.take()
        batteryNow = Journal.level ?? batteryNow
        if [.charging, .full].contains(UIDevice.current.batteryState) { charged = true }
        if let gap, gap > 30 {
            asleep += gap
            longestGap = max(longestGap, gap)
            add("No check for \(Journal.span(gap))")
        } else if let gap { longestGap = max(longestGap, gap) }
        if checks % 30 == 0 { save() }
    }

    @MainActor private static var level: Double? {
        let level = Double(UIDevice.current.batteryLevel)
        return level < 0 ? nil : level * 100
    }
    static func span(_ seconds: Double) -> String { seconds < 90 ? "\(Int(seconds.rounded())) s" : "\(Int((seconds / 60).rounded())) min" }

    var summary: [(String, String)] {
        var out: [(String, String)] = [("Checks", "\(checks)"), ("Longest time without a check", Journal.span(longestGap))]
        if asleep > 0 { out.append(("Without checks in all", Journal.span(asleep))) }
        out.append(("New transfer alerts", "\(delays.count)"))
        if let worst = delays.max() { out.append(("Latest alert", "up to \(Journal.span(worst)) late")) }
        if let a = batteryStart, let b = batteryNow { out.append(("Battery", "\(Int(a)) to \(Int(b))%" + (charged ? ", was charging" : ""))) }
        out.append(("Data used", bytes.formatted(.byteCount(style: .file))))
        return out
    }

    @MainActor var report: String {
        let stamp: (Date) -> String = { $0.formatted(.dateTime.day().month().hour().minute().second()) }
        var out: [String] = ["wlcm test, \(UIDevice.current.model), iOS \(UIDevice.current.systemVersion)"]
        if let started { out.append("From " + stamp(started)) }
        if let ended { out.append("To " + stamp(ended)) }
        for (name, value) in summary { out.append("\(name): \(value)") }
        out.append("")
        for line in lines { out.append(stamp(line.at) + "  " + line.text) }
        return out.joined(separator: "\n")
    }
}
