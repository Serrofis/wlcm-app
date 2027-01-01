// What the PC says about itself, the two automations and the activity, in the current app's words.
import Foundation

private func moment(_ value: Any?, _ skew: Double) -> Date? { number(value).flatMap { $0 > 0 ? Date(timeIntervalSince1970: ($0 + skew) / 1000) : nil } }
func clock(_ date: Date) -> String { date.formatted(Date.FormatStyle(locale: Locale(identifier: "en_GB")).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)) }

/// 1:05 or 0:08
func countdown(_ end: Date, now: Date, most: Double = .infinity) -> String {
    let left = Int(max(0, min(most, end.timeIntervalSince(now).rounded(.up))))
    return String(format: "%d:%02d", left / 60, left % 60)
}

struct Volume: Equatable {
    var all = 0, covered = 0, lost = 0, pending = 0
    init?(_ d: [String: Any]) {
        guard let v = number(d["v"]) else { return nil }
        all = Int(v); covered = Int(number(d["c"]) ?? 0); lost = Int(number(d["l"]) ?? 0); pending = Int(number(d["p"]) ?? 0)
    }
}

/// Today's or Tomorrow's automation
struct Auto: Equatable {
    struct Left: Equatable, Identifiable {
        var id = "", kind = "", label = "", city = "", what = "", why = ""
        var again = false
        var day = ""
        var key: String { kind + id }
    }
    var on = false, here = false, bad = false, again = false
    var until: Date?
    var minutes = 0
    var line = "", wait = ""
    var needs: [Left] = []

    init(_ d: [String: Any], skew: Double) {
        let yes: (Any?) -> Bool = { ($0 as? NSNumber)?.boolValue ?? false }
        on = yes(d["on"]); here = yes(d["here"]); bad = yes(d["bad"]); again = yes(d["again"])
        until = moment(d["until"], skew)
        minutes = Int(number((d["set"] as? [String: Any])?["mins"]) ?? 0)
        line = text(d["line"]); wait = text(d["wait"])
        needs = (d["needs"] as? [[String: Any]] ?? []).map {
            Left(id: text($0["id"]), kind: text($0["kind"]), label: text($0["label"]), city: text($0["city"]), what: text($0["what"]), why: text($0["why"]), again: yes($0["again"]))
        }
    }
    /// A PC with an older wlcm has no stop after 30 minutes: not started from here
    var old: Bool { !on && minutes == 0 }
    static func name(_ day: String) -> String { day == "today" ? "Today’s automation" : "Tomorrow’s automation" }
    func what(_ day: String) -> String {
        let long = minutes == 60 ? "1 hour" : minutes > 60 ? "\(minutes / 60) hours" : "\(minutes == 0 ? 30 : minutes) minutes"
        return (day == "tomorrow" ? "EM, BC & Group and best drivers (in the Hub) for Tomorrow’s transfers, for " : "A/C off and back on, BC & Group and Final BC for Today’s transfers, for ")
            + long + ", then it stops by itself. Nothing goes to Suggested or Companies."
    }
}

/// What the automations do now, next and later
struct Plan: Equatable {
    struct WhatsApp: Equatable {
        var hand = false, down = false, ahead = 0
        var at: Date?
        init?(_ value: Any?, skew: Double) {
            guard let d = value as? [String: Any] else { return nil }
            hand = (d["hand"] as? NSNumber)?.boolValue ?? false
            down = (d["down"] as? NSNumber)?.boolValue ?? false
            ahead = Int(number(d["ahead"]) ?? 0)
            at = moment(d["at"], skew)
        }
        func say(_ now: Date) -> String {
            if hand { return "the group message waits for your Send" }
            if down { return "the group message waits, WhatsApp is not connected" }
            if ahead > 0 { return "the group message waits for \(ahead) other\(ahead > 1 ? "s" : "") in WhatsApp" }
            if let at, at > now { return "the group message goes out in " + countdown(at, now: now) }
            return "the group message is on its way"
        }
    }
    struct Now: Equatable {
        var phase = "", what = "", city = "", step = "", go = ""
        var ids: [String] = []
        var names: [String] = [], index = 0 // its steps, and the one it is at
        var kind = ""
        var goAt: Date?
        var seconds = 0.0
        var bad = false
        var wa: WhatsApp?
        var skip = "" // its key, while it can still be skipped
    }
    struct Stop: Equatable, Identifiable { var id: Int; var at: Date?; var text: String; var about = false; var end = false; var skip: [String: String] = [:]; var kind = ""; var ids: [String] = [] }
    struct Mine: Equatable { var text: String; var done: Bool; var bad: Bool; var note: String; var wa: WhatsApp?; var ids: [String] = []; var skip = "" }

    var now: Now?
    var steps: [Stop] = [] // by the clock, autocancels and the end too
    var mine: [Mine] = []  // what you started yourself
    var skipped: Mine?     // for a minute: what you skipped, with the key for Undo

    static let kinds = ["bcg": "BC & Group", "best": "Best drivers", "final": "Final BC", "acoff": "A/C off", "acon": "A/C back on"]

    init(_ d: [String: Any], skew: Double) {
        if let n = d["now"] as? [String: Any] {
            var out = Now()
            let count = Int(number(n["n"]) ?? 0), names = (n["steps"] as? [Any] ?? []).map { text($0) }, index = Int(number(n["step"]) ?? 0)
            out.phase = text(n["phase"])
            out.city = (text(n["d"]) == "tomorrow" ? "Tomorrow " : "") + text(n["city"])
            out.what = out.city + ": " + (Plan.kinds[text(n["k"])] ?? "") + (count > 1 ? " (\(count))" : "")
            out.names = names; out.index = index; out.kind = Plan.kinds[text(n["k"])] ?? ""
            out.step = names.indices.contains(index) ? names[index] : ""
            out.go = text(n["go"])
            out.ids = (n["ids"] as? [Any] ?? []).map { text($0) }
            out.goAt = moment(n["goAt"], skew)
            out.seconds = number(n["secs"]) ?? 0
            out.bad = (n["bad"] as? NSNumber)?.boolValue ?? false
            out.wa = WhatsApp(n["wa"], skew: skew)
            if d.keys.contains("skip"), number(n["sk"]) == 1 { out.skip = text(n["key"]) }
            now = out
        }
        var all: [(at: Date?, text: String, about: Bool, skip: [String: String], kind: String, ids: [String])] = []
        func skip(_ one: [String: Any]) -> [String: String] {
            let id = text(one["sk"])
            return d.keys.contains("skip") && !id.isEmpty ? ["day": text(one["d"]), "kind": text(one["k"]), "id": id] : [:]
        }
        func about(_ one: [String: Any]) -> [String] { ([one["sk"] ?? ""] + (one["l"] as? [Any] ?? [])).map { text($0) }.filter { !$0.isEmpty } } // its transfers, by number or order
        let after = Int(number(d["after"]) ?? 0)
        for one in d["next"] as? [[String: Any]] ?? [] { let when = moment(one["at"], skew); all.append((when, text(one["t"]), when != nil, skip(one), text(one["k"]), about(one))) }
        for one in d["later"] as? [[String: Any]] ?? [] { all.append((moment(one["at"], skew), text(one["t"]), (one["about"] as? NSNumber)?.boolValue ?? false, skip(one), text(one["k"]), about(one))) }
        let ends = d["stops"] as? [[String: Any]] ?? []
        for one in ends {
            let word = ends.count > 1 ? (text(one["day"]) == "tomorrow" ? "Tomorrow stops" : "Today stops") : "Stops by itself"
            all.append((moment(one["at"], skew), word + (after > 0 ? ", \(after) more after it" : ""), false, [:], "", []))
        }
        all.sort { ($0.at ?? .distantPast) < ($1.at ?? .distantPast) }
        steps = all.enumerated().map { Stop(id: $0.offset, at: $0.element.at, text: $0.element.text, about: $0.element.about, skip: $0.element.skip, kind: $0.element.kind, ids: $0.element.ids) }
        if let s = d["skip"] as? [String: Any], !text(s["g"]).isEmpty { skipped = Mine(text: text(s["t"]), done: true, bad: false, note: "", skip: text(s["g"])) }
        for one in d["mine"] as? [[String: Any]] ?? [] {
            mine.append(Mine(text: text(one["t"]), done: text(one["p"]) == "done", bad: (one["bad"] as? NSNumber)?.boolValue ?? false, note: text(one["s"]), wa: WhatsApp(one["wa"], skew: skew), ids: (one["ids"] as? [Any] ?? [one["sk"] ?? ""]).map { text($0) }.filter { !$0.isEmpty }, skip: text(one["sk"])))
        }
    }

    /// A group message that waits for your Send on the PC
    var hand: String? {
        if let now, now.wa?.hand == true { return now.what }
        return mine.first { $0.wa?.hand == true }?.text
    }
    /// What happens with one transfer right now: for its row
    struct Job: Equatable {
        var phase = "", kind = "", step = "", go = ""
        var index = 0, count = 0
        var goAt: Date?
        var seconds = 0.0
        var bad = false

        /// How much of the row is filled
        func part(_ time: Date) -> Double {
            guard phase == "work" else { return phase == "done" ? 1 : 0 }
            let total = Double(max(1, count))
            var inside = 0.5
            if !go.isEmpty, let goAt, seconds > 0 { inside = 1 - max(0, min(1, goAt.timeIntervalSince(time) / seconds)) }
            return min(1, (Double(index) + inside) / total)
        }
        func word(_ time: Date) -> String {
            switch phase {
            case "soon": return kind + " in " + countdown(goAt ?? time, now: time, most: seconds)
            case "done": return bad ? "Needs you" : kind + " done"
            default:
                let name = step.isEmpty ? kind : step
                if !go.isEmpty, let goAt, goAt > time { return name + " in " + countdown(goAt, now: time, most: seconds) }
                return name + "…"
            }
        }
    }
    func job(_ id: String) -> Job? {
        if let now, now.ids.contains(id), ["soon", "work", "done"].contains(now.phase) {
            return Job(phase: now.phase, kind: now.kind, step: now.step, go: now.go, index: now.index, count: now.names.count, goAt: now.goAt, seconds: now.seconds, bad: now.bad)
        }
        guard let own = mine.first(where: { $0.ids.contains(id) }) else { return nil }
        return Job(phase: own.done ? "done" : "work", kind: own.text, step: "", index: 0, count: 1, bad: own.bad)
    }

    struct Dial { var ring: String; var part: Double; var small: String; var title: String; var line: String; var bad = false }
    /// The circle and its two lines, as on the PC
    func dial(_ time: Date, wait: String) -> Dial {
        if let now, now.phase != "" {
            let wa = now.wa?.say(time)
            switch now.phase {
            case "look": return Dial(ring: "…", part: 1, small: "Reading the notes", title: now.city, line: nextLine)
            case "soon":
                let left = max(0, min(now.seconds, now.goAt?.timeIntervalSince(time) ?? 0))
                return Dial(ring: "\(Int(left.rounded(.up)))", part: now.seconds > 0 ? left / now.seconds : 0, small: "Starts in \(countdown(now.goAt ?? time, now: time, most: now.seconds))", title: now.what, line: "Stop now and nothing is sent")
            case "done": return Dial(ring: now.bad ? "!" : "✓", part: 1, small: now.bad ? "Needs you" : "Done", title: now.what, line: now.bad ? now.step : (wa ?? nextLine), bad: now.bad)
            default:
                var line = wa ?? now.step
                if wa == nil, !now.go.isEmpty, let at = now.goAt, at > time { line += (now.go == now.step ? "" : ", " + now.go) + " in " + countdown(at, now: time, most: now.seconds) }
                let count = max(1, now.names.count)
                return Dial(ring: now.names.count > 1 ? "\(now.index + 1)/\(count)" : "…", part: (Double(now.index) + 0.5) / Double(count), small: "Now", title: now.what, line: line)
            }
        }
        guard let next = steps.first(where: { ($0.at ?? .distantPast) > time }), let at = next.at else {
            return Dial(ring: "…", part: 1, small: "Waiting", title: wait.isEmpty ? "Looking for the next step" : wait, line: nextLine)
        }
        let left = at.timeIntervalSince(time)
        return Dial(ring: left < 60 ? "\(Int(left))s" : "\(Int((left / 60).rounded(.up)))m", part: min(1, left / 1800), small: "Waiting", title: "Nothing to do until \(clock(at))", line: "Then " + next.text)
    }
    private var nextLine: String { steps.first.map { "Next: " + $0.text } ?? "" }
}

/// The line under the title, the Watch and History pages and the activity
struct PcInfo: Equatable {
    struct Watch: Equatable, Identifiable { var id = "", item = "", city = "", note = ""; var end: Date?; var driver = false }
    var seen: Date?
    var page = "", version = "", mode = "", waitLine = ""
    var whatsapp: Bool?
    var refreshOn: Bool?
    var refresh: Date?
    var run: (day: String, city: String, stopping: Bool)?
    var lock: (day: String, next: Date?)?
    var shift: ShiftNumbers?
    var hub: HubWarning?
    var acOff: [Watch] = [], reminders: [Watch] = []
    var nowLine = "", nowTone = ""
    var activity: [LogLine] = []
    var later: Bool { page.hasPrefix("days_") }

    init() {}
    init(_ state: [String: Any], _ status: [String: Any], skew: Double, pcSkew: Double) {
        seen = moment(state["at"], skew)
        page = text(status["page"]); version = text(status["v"]); mode = text(status["mode"])
        whatsapp = (status["waOk"] as? NSNumber)?.boolValue
        if let r = status["refresh"] as? [String: Any] { refreshOn = (r["on"] as? NSNumber)?.boolValue ?? false; refresh = moment(r["next"], pcSkew) }
        let waiting = Int(number(status["waiting"]) ?? 0), running = Int(number(status["running"]) ?? 0)
        if waiting + running > 0 { waitLine = "\(waiting) waiting · \(running) running" }
        if let r = status["run"] as? [String: Any] { run = (text(r["day"]), text(r["city"]), (r["stop"] as? NSNumber)?.boolValue ?? false) }
        if let l = status["dayLock"] as? [String: Any] { lock = (text(l["day"]), moment(l["next"], pcSkew)) }
        shift = ShiftNumbers(status["sh"], skew: pcSkew)
        hub = HubWarning(status["hubq"], skew: pcSkew)
        let watch = status["watch"] as? [String: Any] ?? [:]
        let read: (Any?) -> [Watch] = { value in
            (value as? [[String: Any]] ?? []).enumerated().map { n, one in
                Watch(id: "\(n)" + text(one["id"]), item: text(one["t"]), city: text(one["city"]), note: text(one["note"]), end: moment(one["end"], pcSkew), driver: number(one["asg"]) == 1)
            }.sorted { ($0.end ?? .distantPast) < ($1.end ?? .distantPast) }
        }
        acOff = read(watch["ac"]); reminders = read(watch["rem"])
        nowLine = text(status["now"]); nowTone = text(status["nowTone"])
        activity = (state["activity"] as? [[String: Any]] ?? []).enumerated().compactMap { LogLine($0.element, id: $0.offset, skew: pcSkew) }.reversed()
    }

    static func == (a: PcInfo, b: PcInfo) -> Bool {
        a.seen == b.seen && a.page == b.page && a.version == b.version && a.mode == b.mode && a.waitLine == b.waitLine && a.whatsapp == b.whatsapp
            && a.refresh == b.refresh && a.refreshOn == b.refreshOn && a.run?.day == b.run?.day && a.run?.city == b.run?.city && a.lock?.day == b.lock?.day
            && a.shift == b.shift && a.hub == b.hub && a.acOff == b.acOff && a.reminders == b.reminders && a.nowLine == b.nowLine && a.activity == b.activity
    }
}

/// One line of "wlcm activity": when, which transfer, what was done, how it went
struct LogLine: Equatable, Identifiable {
    var id = 0
    var at = Date()
    var order = "", subject = "", what = "", kind = "other", who = ""
    var pc = false

    init?(_ d: [String: Any], id: Int, skew: Double) {
        let full = text(d["x"])
        guard !full.isEmpty, number(d["h"]) != 1, number(d["s"]) != 1, let when = moment(d["at"], skew) else { return nil }
        if full.found(#"^(?:[✓✗]\s*)?City Manager [^:]*: (?:generating the image|click here to view|opening \d+ transfer tab)"#) { return nil }
        self.id = id
        at = when
        pc = text(d["m"]) == "pc"
        var raw = full.without(#"^(?:[✓✗]\s*)?(?:🤖\s*)?"#)
        who = raw.hasPrefix("📱") ? "you" : raw.hasPrefix("🔁") ? "relay" : raw.found(#"^(?:Automations|City Manager|Ops Hub)\b"#) ? "auto" : ""
        raw = raw.without(#"^📱\s*(?:Phone:\s*)?"#).without(#"^🔁\s*(?:Relay:\s*)?"#).without(#"^Automations\s*·\s*(?:CRM:\s*)?"#).without(#"^wlcm:\s*"#)
        let bad = full.hasPrefix("✗") || ["bad", "err", "error"].contains(text(d["k"])) || raw.found(#"(?i)\bNOT (?:done|sent)\b|\bfailed\b"#)
        order = raw.match(#"#w-\d+-\d+"#) ?? ""
        if raw.hasPrefix("WhatsApp"), raw.contains("→") {
            kind = "wa"; what = raw
        } else {
            let rest = raw.without(#"#w-\d+-\d+\s*(?:\([^)]*\))?\s*"#).without(#"^\s*[—·-]\s*"#).without(#"\s+[—·]\s*$"#)
            (kind, what) = LogLine.short(rest)
        }
        if what.count > 160 { what = what.prefix(159) + "…" }
        if bad { kind = "ac"; if !what.found(#"NOT|failed|✗"#) { what += " — failed" } }
    }

    private static func short(_ raw: String) -> (String, String) {
        if raw.found("(?i)nothing to do") { return ("other", "Checked: nothing to do") }
        let t = raw.without(#"(?i)\b(?:before|at|until|to)\s+final\s*bc\b[^→,·]*"#)
        var out: [String] = [], kind = "other"
        let final = t.found(#"(?i)final\s*bc"#)
        if final { out.append("Final BC"); kind = "final" }
        if t.found(#"(?i)suggested|\bsugg\b"#) { out.append("Sent to suggested"); if kind == "other" { kind = "sugg" } }
        if t.found(#"(?i)\braised?\b"#) || t.found(#"\+\d+(?:[.,]\d+)?%"#) {
            let percent = t.match(#"\d+(?:[.,]\d+)?\s*%"#)
            out.insert(percent.map { "Raised +" + $0 } ?? "Raised", at: 0)
            if kind == "other" { kind = "raise" }
        }
        if !final, t.found(#"(?i)\bbc\b|bc&g|bc and group|broadcast"#) { out.append(t.found("(?i)group|bc&g") ? "BC and Group" : "BC"); if kind == "other" { kind = "bc" } }
        if t.found(#"(?i)a/c\s*off|auto-?cancel off"#) { out.append("A/C Off"); if kind == "other" { kind = "ac" } } else if t.found("(?i)auto-?cancel") { out.append("Auto-cancel"); if kind == "other" { kind = "ac" } }
        if out.isEmpty, t.found(#"\bEM\b|^\s*em\b"#) { return ("em", "EM") }
        // a short line says enough by itself; a long one is told in the words above
        return (kind, out.isEmpty || raw.count <= 60 ? raw : out.joined(separator: " · "))
    }
}

extension String {
    func found(_ pattern: String) -> Bool { range(of: pattern, options: .regularExpression) != nil }
    func match(_ pattern: String) -> String? { range(of: pattern, options: .regularExpression).map { String(self[$0]) } }
    func without(_ pattern: String) -> String { replacingOccurrences(of: pattern, with: "", options: .regularExpression) }
}
