// Reads the box every few seconds, notices new transfers on Today and keeps the shift card right.
import ActivityKit
import SwiftUI
import WidgetKit

struct Need: Identifiable, Equatable {
    var row: Row
    var kind: String
    var action: String
    var word: String
    var deadline: Date?
    var id: String { row.id + "|" + action }
}

@MainActor final class Watcher: ObservableObject {
    static let shared = Watcher()
    typealias CardState = ShiftAttributes.ContentState

    @Published var paired = Keychain.token != nil
    @Published private(set) var rows: [Row] = []
    @Published private(set) var shiftEnd = UserDefaults.standard.object(forKey: "shiftEnd") as? Date
    @Published private(set) var lastCheck: Date?
    @Published private(set) var problem: String?
    @Published private(set) var pcOn = true
    @Published private(set) var autos: [String: Auto] = [:]  // today, tomorrow: what the PC says
    @Published private(set) var plan: Plan?
    @Published private(set) var pc = PcInfo()
    @Published private(set) var volume: Volume?
    @Published private(set) var listAt: Date?
    @Published var open: String?   // the transfer whose page is open
    @Published private(set) var journal = Journal.load()
    @Published var notice: String?
    @Published var target: String? // the transfer whose Quickbar is open
    @Published var wide: Bool? // the iPad: list left, transfer right; nil until the screen is measured
    @Published private(set) var outs: [Out] = []       // WhatsApp messages and contacts that wait for this device
    @Published var outOpened = Set(UserDefaults.standard.stringArray(forKey: "outOpened") ?? []) { didSet { store.set(Array(outOpened.suffix(100)), forKey: "outOpened") } }
    @Published var sending = false                     // their page is open
    @Published private(set) var preparing: Date?       // asked for just now
    var active = false
    private(set) var demoing = false // made-up transfers: nothing is read or sent


    private let store = UserDefaults.standard
    private var loop: Task<Void, Never>?
    private var seen = Set(UserDefaults.standard.stringArray(forKey: "seen") ?? [])
    private var hold = UserDefaults.standard.dictionary(forKey: "hold") as? [String: Double] ?? [:] // need id: quiet until
    private var fresh = Set<String>()      // alerted in this shift
    private var pressed: [String: Date] = [:]
    private var pcAwaySince: Date?, pcBackSince: Date?
    private var pcTold = false
    private var outIds: [String]?
    private var widgetSaid = "", widgetAt = Date.distantPast
    private var refusals = 0
    private var hubTold = ""
    private var before = UserDefaults.standard.object(forKey: "before") as? Date // the check before this one, also after a restart
    private var card: Activity<ShiftAttributes>?
    private var planned: Shift?
    private var shown: (state: CardState, at: Date)?
    private var flash: (state: CardState, until: Date)?

    var onShift: Bool { shiftEnd != nil }
    /// Your shifts as the PC reads them from the calendar: this one (or the last) and the next. Kept, so that one also starts without the box.
    struct Shift: Codable, Equatable { var start: Date, end: Date }
    @Published private(set) var shifts: [Shift] = (UserDefaults.standard.data(forKey: "shifts")).flatMap { try? JSONDecoder().decode([Shift].self, from: $0) } ?? []
    var nextShift: Shift? { shifts.first { $0.start > Date() && $0.end != shiftEnd } }
    /// Awake between the shifts too, so that the next one starts with the app closed. It costs battery.
    @Published var ready = UserDefaults.standard.bool(forKey: "ready") {
        didSet {
            store.set(ready, forKey: "ready")
            if ready { resume() } else if !onShift { Awake.shared.stop() }
        }
    }
    private var offRead = Date.distantPast
    /// Today's automation, while it runs
    var auto: Auto? { autos["today"].flatMap { $0.on ? $0 : nil } }
    var running: [String] { ["today", "tomorrow"].filter { autos[$0]?.on == true } }
    /// What the running automations left for you
    var left: [Auto.Left] { running.flatMap { day in (autos[day]?.needs ?? []).map { var one = $0; one.day = day; return one } } }
    var today: [Row] { rows.filter { $0.day == "today" } }
    func row(_ id: String) -> Row? { rows.first { $0.id == id } }

    // MARK: the shift

    /// Starts and ends with the calendar. In front of you it starts up to 15 minutes early, as the PC does.
    private func followCalendar() async {
        if let s = pc.shift, !demoing {
            let whole: (Date) -> Date = { Date(timeIntervalSince1970: ($0.timeIntervalSince1970 / 60).rounded() * 60) } // the clocks' difference moves a little at every check
            var list: [Shift] = []
            if let a = s.start, let b = s.end { list.append(Shift(start: whole(a), end: whole(b))) }
            if s.next.count > 1 { list.append(Shift(start: whole(s.next[0]), end: whole(s.next[1]))) }
            if !list.isEmpty, list != shifts { shifts = list; store.set(try? JSONEncoder().encode(list), forKey: "shifts") }
        }
        let now = Date(), early: TimeInterval = active || onShift ? 900 : 0
        if let one = shifts.first(where: { now >= $0.start.addingTimeInterval(-early) && now < $0.end }) {
            if shiftEnd == nil { await startShift(until: one.end) } else if shiftEnd != one.end { shiftEnd = one.end; store.set(one.end, forKey: "shiftEnd") }
        } else if onShift, pc.shift != nil || shiftEnd! <= now { await endShift() }
        planNext()
    }

    /// The next shift's card, which iOS shows by itself at its start, and an alert when the app does not check by then
    private func planNext() {
        let next = nextShift
        Alerts.shift(next?.start)
        guard active else { return } // iOS takes a new card only from an open app
        let waiting = Activity<ShiftAttributes>.activities.filter { $0.activityState == .pending }
        if let next, waiting.count == 1, waiting[0].attributes.started == next.start, waiting[0].content.state.until == next.end { return }
        for old in waiting { Task { await old.end(nil, dismissalPolicy: .immediate) } }
        guard let next, planned != next, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        planned = next // asked once: a refusal is not repeated every 5 seconds
        let state = CardState(mode: .quiet, city: "Your shift has started", line: "Open wlcm once, then the alerts come", until: next.end)
        do {
            _ = try Activity.request(attributes: ShiftAttributes(started: next.start), content: ActivityContent(state: state, staleDate: nil), pushType: nil, style: .standard,
                                     alertConfiguration: AlertConfiguration(title: "Your shift has started", body: "Open wlcm once, then the alerts come.", sound: .default), start: next.start)
        } catch { journal.add("The next shift's card was not planned: \(error.localizedDescription)") }
    }

    private func startShift(until end: Date) async {
        shiftEnd = end
        store.set(end, forKey: "shiftEnd")
        store.set(false, forKey: "baseline") // what is on Today now is not new
        fresh = []
        hold = [:]
        pcTold = false
        journal.begin()
        lastCheck = nil
        before = nil
        await Alerts.ask()
        Alerts.expiry()
        resume()
    }

    func endShift() async {
        shiftEnd = nil
        store.removeObject(forKey: "shiftEnd")
        if !ready { Awake.shared.stop() }
        Alerts.watchdog(false)
        journal.ended = Date()
        journal.add("Shift ended")
        for one in Activity<ShiftAttributes>.activities where one.activityState != .pending { await one.end(nil, dismissalPolicy: .immediate) }
        card = nil
        shown = nil
    }

    /// The app came to the front, or iOS started it again.
    func resume() {
        guard !demoing else { return }
        if onShift || ready {
            Awake.shared.woke = { [weak self] in Task { @MainActor in self?.run() } }
            Awake.shared.start()
        }
        if active { Alerts.expiry() }
        run()
    }

    private func run() {
        guard loop == nil, paired, !demoing else { return }
        loop = Task {
            while !Task.isCancelled && paired && (active || onShift || ready) {
                if active || onShift || Date().timeIntervalSince(offRead) > 300 { offRead = Date(); await tick() } else { await followCalendar() }
                try? await Task.sleep(for: .seconds(5))
            }
            loop = nil
        }
    }

    // MARK: one check

    private func tick() async {
        await followCalendar()
        do {
            async let a = Relay.call("/api/state")
            async let b = Relay.call("/api/list")
            let (state, list) = try await (a, b)
            take(state, list)
            await followCalendar()
            await outRead((state["out"] as? [Any] ?? []).map { text($0) })
            refreshWidgets()
            problem = nil
            refusals = 0
            let gap = before.map { Date().timeIntervalSince($0) }
            lastCheck = Date()
            before = lastCheck
            if onShift {
                journal.check(gap: gap)
                spot(gap ?? 0)
                store.set(before, forKey: "before")
                watchPc()
                Alerts.watchdog(true)
            }
        } catch {
            if (error as? RelayError)?.unpaired == true { refusals += 1 } else { refusals = 0 }
            if refusals >= 3 { // this device was pushed out by newer ones, not a hiccup
                refusals = 0
                if onShift { Alerts.say("unpaired", "wlcm is no longer paired", "Alerts stopped. Open it and pair it with the PC again.") }
                await endShift()
                unpair()
            }
            problem = error.localizedDescription
        }
        await paint()
    }

    private func take(_ state: [String: Any], _ list: [String: Any]) {
        let s = state["state"] as? [String: Any] ?? [:], status = s["status"] as? [String: Any] ?? [:]
        let here = Date().timeIntervalSince1970 * 1000
        let skew = here - (number(state["now"]) ?? here)
        pcOn = (number(state["now"]) ?? 0) - (number(s["at"]) ?? 0) < 60000

        // moments the PC wrote are on the PC's clock
        let pcSkew = number(status["pcNow"]).map { (number(s["at"]) ?? here) + skew - $0 } ?? skew
        var days: [String: Auto] = [:]
        for (day, key) in [("today", "ta"), ("tomorrow", "tn")] { days[day] = (status[key] as? [String: Any]).map { Auto($0, skew: pcSkew) } }
        autos = days
        plan = (status["tp"] as? [String: Any]).map { Plan($0, skew: pcSkew) }
        pc = PcInfo(s, status, skew: skew, pcSkew: pcSkew)
        settings = Settings(status)
        hubKept = ((status["hub"] as? [String: Any])?["steps"] as? [String: Any] ?? [:]).filter { ($0.value as? NSNumber)?.boolValue == true }.map(\.key)
        if let hub = pc.hub, onShift, !demoing, hubTold != hub.id { hubTold = hub.id; Alerts.say("hub", "The Hub asks before a broadcast", hub.name + ": open wlcm to answer.") }

        let l = list["list"] as? [String: Any] ?? [:], at = number(l["at"]) ?? 0
        rows = (l["rows"] as? [[String: Any]] ?? []).compactMap { Row($0, at: at, skew: skew) }
        listAt = at > 0 ? Date(timeIntervalSince1970: (at + skew) / 1000) : nil
        volume = (l["vol"] as? [String: Any]).flatMap(Volume.init)
    }

    /// New = on Today now, and never seen before on any day. An empty Today means the PC shows other days: nothing changes.
    private func spot(_ gap: Double) {
        let now = today
        guard !now.isEmpty else { return }
        let new = now.filter { !seen.contains($0.id) }
        let first = !store.bool(forKey: "baseline")
        seen.formUnion(rows.map(\.id))
        if seen.count > 3000 { seen = Set(rows.map(\.id)) }
        if !new.isEmpty || first { store.set(Array(seen), forKey: "seen"); store.set(true, forKey: "baseline") }
        for id in fresh where !now.contains(where: { $0.id == id }) { Alerts.drop(id); fresh.remove(id) }
        // somebody took care of it: no reminder any more
        for row in now {
            for (key, done) in [(row.id + "|bcg", !row.noTag), (row.id + "|acoff", row.acOff)] where done && hold[key] != nil { hold[key] = nil; Alerts.drop(row.id) }
        }
        guard !first, !new.isEmpty else { return }
        fresh.formUnion(new.map(\.id))
        Alerts.new(new, silent: auto != nil)
        for row in new {
            journal.delays.append(gap)
            journal.add("New: \(row.city) \(row.time), up to \(Journal.span(gap)) late")
        }
    }

    /// The PC asleep or the CRM closed: told once, again only after it was back for 5 minutes.
    private func watchPc() {
        if pcOn {
            pcAwaySince = nil
            pcBackSince = pcBackSince ?? Date()
            if pcTold, let back = pcBackSince, Date().timeIntervalSince(back) > 300 { pcTold = false }
        } else {
            pcBackSince = nil
            pcAwaySince = pcAwaySince ?? Date()
            guard !pcTold, let away = pcAwaySince, Date().timeIntervalSince(away) > 60 else { return }
            pcTold = true
            journal.add("The PC was not connected")
            Alerts.say("pc", "The PC is not connected", "It sleeps, or the CRM is closed. No new transfers come in.", category: "PC")
        }
    }

    // MARK: what needs you

    var needs: [Need] {
        let now = Date()
        var out: [Need] = []
        for row in today where (row.pickup ?? .distantFuture) > now {
            if let ac = row.ac, ac > now, ac.timeIntervalSince(now) <= 600 {
                out.append(Need(row: row, kind: "Cancels by itself soon", action: "acoff", word: "A/C", deadline: ac))
            } else if row.noTag, auto == nil { // while it runs, the automation takes these
                let ac = row.ac.flatMap { $0 > now && $0 < (row.pickup ?? .distantFuture) ? $0 : nil }
                out.append(Need(row: row, kind: fresh.contains(row.id) ? "New on Today" : "No tag yet", action: "bcg", word: ac != nil ? "A/C" : "Pickup", deadline: ac ?? row.pickup))
            }
        }
        return out.filter { (hold[$0.id] ?? 0) < now.timeIntervalSince1970 }
            .sorted { ($0.deadline ?? .distantFuture, $0.id) < ($1.deadline ?? .distantFuture, $1.id) }
    }

    func note(_ text: String) { journal.add(text) }

    private func quiet(_ need: String, _ seconds: Double) {
        let now = Date().timeIntervalSince1970
        hold = hold.filter { $0.value > now }
        hold[need] = now + seconds
        store.set(hold, forKey: "hold")
        objectWillChange.send()
    }

    func snooze(_ item: String, action: String = "bcg", alert: Bool) async {
        if alert, let row = self.row(item) { Alerts.later(Alerts.info(row)) }
        quiet(item + "|" + action, 600)
        journal.add("Remind me in 10 minutes: \(row(item)?.city ?? item)")
        await paint()
    }

    /// Sends one button to the PC. Returns what went wrong, or nil. The same button twice within a minute goes out once.
    func send(_ action: String, _ item: String, _ city: String, raise: String = "", note: String = "", custom: String = "") async -> String? {
        let removes = note == "__removelast__"
        let key = item + "|" + action + (removes ? "|" + custom : "") // removing a note right after an Apply is another press
        if let at = pressed[key], Date().timeIntervalSince(at) < 60 { return nil }
        pressed[key] = Date()
        do {
            try await Relay.send(action, item, raise: raise, note: note, custom: custom)
            journal.add("Sent to the PC: \(Act.name(action)) \(city)")
            if !item.isEmpty, !removes {
                Alerts.drop(item)
                quiet(key, 600) // no tag after 10 minutes: it needs you again
                if ["bc", "final", "apply"].contains(action) { quiet(item + "|bcg", 600) }
            }
            await paint()
            return nil
        } catch {
            pressed[key] = nil
            journal.add("Not sent: \(Act.name(action)) \(city): \(error.localizedDescription)")
            return error.localizedDescription
        }
    }

    // MARK: the shift card

    /// A button of the shift card.
    func press(_ press: String, _ item: String, _ action: String) async {
        if lastCheck == nil { await tick() } // iOS started the app only for this button
        run()
        let city = row(item)?.city ?? shown?.state.city ?? ""
        func show(_ mode: CardState.Mode, _ line: String, _ seconds: Double) {
            flash = (CardState(mode: mode, item: item, city: item.isEmpty ? "" : city, line: line, action: action), Date().addingTimeInterval(seconds))
        }
        switch press {
        case "ask":
            show(.sure, action == "stop" ? "Today’s automation stops. You can start it again in the app." : Act.what(action), 45)
        case "yes", "wake":
            let what = press == "wake" ? "wake" : action
            if let error = await send(what, item, city) { show(.failed, error, 120) } else {
                show(.sent, what == "wake" ? "It can take a minute until it is back." : "The PC does it now.", what == "wake" ? 60 : 20)
            }
        case "later":
            await snooze(item, action: action, alert: !action.isEmpty)
            flash = nil
        default:
            flash = nil
        }
        await paint()
    }

    private func wanted() -> CardState {
        if let flash, flash.until > Date() { return flash.state }
        flash = nil
        if !pcOn { return CardState(mode: .away, line: "It sleeps, or the CRM is closed.", action: "wake") }
        let volume = self.volume.map { "\($0.all) in all · \($0.covered) covered · \($0.lost) lost" } ?? ""
        let counts = "\(today.count) unassigned, \(today.filter(\.noTag).count) untagged"
        if let auto { // the automation does the rest: only what it left for you, otherwise the day's counts
            if let one = needs.first { // about to cancel although the automation should have turned A/C off
                return CardState(mode: .need, item: one.row.id, kind: one.kind, city: one.row.city, word: one.word, deadline: one.deadline, line: "The automation did not turn A/C off", action: one.action, more: needs.count - 1 + auto.needs.count)
            }
            if let one = auto.needs.first {
                return CardState(mode: .need, item: one.id, kind: "Needs you: " + one.what, city: one.city, line: one.why, more: auto.needs.count - 1, left: one.kind, again: one.again)
            }
            if let hand = plan?.hand { return CardState(mode: .auto, city: "WhatsApp waits for your Send", line: hand, action: "stop", until: auto.until) }
            return CardState(mode: .auto, city: counts, line: volume, action: "stop", until: auto.until)
        }
        let all = needs
        guard let first = all.first else { return CardState(mode: .quiet, city: today.isEmpty ? "Nothing on Today" : counts, line: volume.isEmpty ? "Nothing needs you now" : volume, until: shiftEnd) }
        let row = first.row
        let line = [row.time, row.partner, row.car, row.price].filter { !$0.isEmpty }.joined(separator: " · ")
        return CardState(mode: .need, item: row.id, kind: first.kind, city: row.city, word: first.word, deadline: first.deadline, line: line, action: first.action, more: all.count - 1)
    }

    private func paint() async {
        guard onShift, lastCheck != nil || flash != nil else { return }
        // iOS ends a card after 8 hours, and lets a new one start only while the app is open
        for extra in Activity<ShiftAttributes>.activities where card != nil && extra.id != card?.id && [.active, .stale].contains(extra.activityState) { await extra.end(nil, dismissalPolicy: .immediate) } // the planned one came up beside it
        if active, let old = card, Date().timeIntervalSince(old.attributes.started) > 2 * 3600 { await old.end(nil, dismissalPolicy: .immediate); card = nil; shown = nil }
        if card == nil { card = Activity<ShiftAttributes>.activities.first { $0.activityState == .active || $0.activityState == .stale } }
        if let state = card?.activityState, state == .ended || state == .dismissed { card = nil; shown = nil }
        var state = wanted()
        state.checked = shown?.state.checked ?? Date()
        if let shown, shown.state == state, Date().timeIntervalSince(shown.at) < 45, card != nil { return }
        state.checked = lastCheck ?? Date()
        let content = ActivityContent(state: state, staleDate: state.checked.addingTimeInterval(150))
        if let card { await card.update(content) } else {
            guard active, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
            do { card = try Activity.request(attributes: ShiftAttributes(started: Date()), content: content) } catch { journal.add("The shift card did not start: \(error.localizedDescription)") }
        }
        shown = (state, Date())
    }

    // MARK: pairing

    func pair(_ code: String) async -> String? {
        do {
            let out = try await Relay.call("/api/pair", ["code": code])
            guard let token = out["token"] as? String else { return "The box sent no key" }
            Keychain.token = token
            guard Keychain.token == token else { return "The key could not be saved on this device" }
            paired = true
            problem = nil
            run()
            return nil
        } catch { return error.localizedDescription }
    }

    func unpair() {
        Keychain.token = nil
        paired = false
        rows = []
        shifts = []
        store.removeObject(forKey: "shifts")
        Alerts.shift(nil)
        for old in Activity<ShiftAttributes>.activities where old.activityState == .pending { Task { await old.end(nil, dismissalPolicy: .immediate) } }
    }

    // MARK: a transfer's page

    private(set) var cards: [String: (card: [String: Any], at: Date)] = [:]

    /// Reads one transfer through the PC, as the current app does. Kept for a while, so its Quickbar opens at once.
    func read(_ id: String, fresh: Bool = false) async throws -> [String: Any] {
        if !fresh, let kept = cards[id], Date().timeIntervalSince(kept.at) < 60 { return kept.card }
        #if DEBUG
        if demoing { return Demo.card(id) }
        #endif
        let asked = number(try await Relay.call("/api/command", ["type": "detail", "item": id])["now"]) ?? 0
        for _ in 0..<25 {
            try await Task.sleep(for: .seconds(1.2))
            guard let detail = try await Relay.call("/api/detail")["detail"] as? [String: Any], let card = detail["card"] as? [String: Any],
                  text(card["id"]) == id, (number(detail["at"]) ?? 0) >= asked else { continue }
            if cards.count > 60 { cards = [:] }
            cards[id] = (card, Date())
            return card
        }
        throw RelayError(text: "The PC did not answer in 30 s.")
    }

    // MARK: the days and their automations

    /// The PC shows one page at a time: Today and Tomorrow, or 2-4 days.
    func page(later: Bool) async {
        guard !demoing, !pc.page.isEmpty, later != pc.later else { return }
        do { try await Relay.call("/api/command", ["type": "page", "item": later ? "days_2_4" : "today_tomorrow"]) } catch { notice = "The PC did not change its page: \(error.localizedDescription)" }
    }

    /// Start or Stop of a day's automation, or of a day run (Start, Lock, Stop).
    func automation(_ day: String, _ value: String, run: Bool = false) async {
        guard !demoing else { return }
        do {
            try await Relay.call("/api/command", run ? ["type": "dayrun", "day": day, "value": value] : ["type": day, "value": value])
            journal.add("Sent to the PC: \(value) \(day)")
        } catch { notice = "Not sent: \(error.localizedDescription)" }
    }

    // MARK: Booking.com, the Hub and the settings

    /// Pressed here, and the PC has not shown it yet
    @Published private(set) var lateSent: [String: Bool] = [:]
    @Published var skipping: Set<[String: String]> = []
    @Published private(set) var wished: [String: String] = [:]
    @Published private(set) var settings = Settings()
    @Published private(set) var hubDone = "" // the warning answered here
    private(set) var hubKept: [String] = []  // the steps last ticked in the Hub on the PC

    func late(_ row: Row, _ yes: Bool) async {
        lateSent[row.id] = yes
        do {
            if !demoing { try await Relay.call("/api/command", ["type": "bk", "item": row.id, "value": yes ? "yes" : "no"]) }
            journal.add("Sent to the PC: \(yes ? "cancel" : "do not cancel") \(row.city) by itself")
            try? await Task.sleep(for: .seconds(40))
        } catch { notice = "Not sent: \(error.localizedDescription)" }
        lateSent[row.id] = nil
    }

    func hubAnswer(_ id: String, _ value: String) async {
        do {
            if !demoing { try await Relay.call("/api/command", ["type": "hubwarn", "item": id, "value": value]) }
            hubDone = id
        } catch { notice = "Not sent: \(error.localizedDescription)" }
    }

    func hubRun(_ row: Row, _ steps: [String], percent: Double, note: String) async -> String? {
        let key = row.id + "|hub"
        if let at = pressed[key], Date().timeIntervalSince(at) < 60 { return "Already sent. Wait a minute before you run it again." }
        pressed[key] = Date()
        do {
            if !demoing { try await Relay.call("/api/command", ["type": "hubrun", "items": [row.id], "steps": steps, "pct": percent, "note": note]) }
            journal.add("Sent to the PC: Hub steps \(row.city)")
            return nil
        } catch { pressed[key] = nil; return error.localizedDescription }
    }

    /// One setting of wlcm on the PC. The switch shows the wish until the PC reports it, 10 s at most.
    func set(_ key: String, _ value: String, _ command: [String: Any]) {
        if key != "reload" { wished[key] = value }
        Task {
            do { if !demoing { try await Relay.call("/api/command", command.merging(["type": "set"]) { $1 }) }; if key == "reload" { notice = "Sent to the PC: refresh the CRM" } else { try? await Task.sleep(for: .seconds(10)) } } catch { notice = "Not changed: \(error.localizedDescription)" }
            if wished[key] == value { wished[key] = nil }
        }
    }

    /// Leaves out one action of the automation panel, or puts it back. "…" until the PC reports it, 6 s at most.
    func skip(_ which: [String: String], _ what: String, undo: Bool = false) {
        guard !skipping.contains(which) else { return }
        skipping.insert(which)
        Task {
            do {
                if !demoing { try await Relay.call("/api/command", which.merging(["type": "set", "item": "ta", "key": undo ? "unskip" : "skip"]) { $1 }) }
                journal.add("Sent to the PC: \(undo ? "undo the skip of" : "skip") \(what)")
                try? await Task.sleep(for: .seconds(6))
            } catch { notice = "\(undo ? "Undo" : "Skip") \(what): \(error.localizedDescription)" } // without an answer it does not say that it failed
            skipping.remove(which)
        }
    }

    // MARK: messages this device sends through WhatsApp

    /// Asks the PC to prepare the messages for the ticked people, or to send their contacts here.
    func pick(_ id: String, _ people: [String], add: Bool, send: Bool, all: Bool) async -> String? {
        do {
            if !demoing { try await Relay.call("/api/command", ["type": "pick", "op": "go", "items": [id], "people": people, "add": add, "send": send, "all": all]) }
            journal.add("Sent to the PC: \(send ? "messages" : "contacts") for \(people.count) in \(row(id)?.city ?? id)")
            preparing = Date()
            return nil
        } catch { return error.localizedDescription }
    }

    private func outRead(_ ids: [String]) async {
        if let at = preparing, Date().timeIntervalSince(at) > 90 { preparing = nil }
        guard ids != outIds else { return }
        guard !ids.isEmpty else { outIds = ids; outs = []; return }
        guard let got = try? await Relay.call("/api/out")["items"] as? [[String: Any]] else { return } // again at the next check
        let before = outIds
        outIds = ids
        outs = got.map { Out($0) }
        guard let new = outs.first(where: { before?.contains($0.id) == false }) else { return }
        if preparing != nil, active { preparing = nil; sending = true } else if onShift, !active {
            Alerts.say("out", outs.count > 1 ? "\(outs.count) WhatsApp messages to send" : new.contacts.isEmpty ? "WhatsApp to send: \(new.to)" : "Contacts to add", "Open wlcm, they go out from this device.")
        }
    }

    func outAnswer(_ one: Out, _ sent: Bool) async -> String? {
        do { if !demoing { try await Relay.call("/api/out", ["id": one.id, "sent": sent]) } } catch {
            guard error.localizedDescription.contains("no longer waiting") else { return error.localizedDescription }
        }
        journal.add("\(sent ? "Sent" : "Not sent") from this device: \(one.contacts.isEmpty ? one.to : "contacts")")
        outs.removeAll { $0.id == one.id }
        outOpened.remove(one.id)
        return nil
    }

    /// The transfers' picture of a message, as a file that can be shared
    func picture(_ id: String) async throws -> URL {
        let data = text(try await Relay.call("/api/outimg?id=" + id)["image"]), parts = data.split(separator: ",", maxSplits: 1)
        guard parts.count == 2, let bytes = Data(base64Encoded: String(parts[1])) else { throw RelayError(text: "it is no longer there") }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("transfers." + (parts[0].contains("jpeg") ? "jpg" : "png"))
        try bytes.write(to: file)
        return file
    }

    /// The widgets read by themselves every 20 minutes. Sooner when something changed, but iOS counts these while the app is closed.
    private func refreshWidgets() {
        let now = needs.map(\.id).joined() + "\(today.count)|\(auto != nil)|\(pcOn)"
        guard now != widgetSaid, Date().timeIntervalSince(widgetAt) > (active ? 60 : 900) else { return }
        widgetSaid = now
        widgetAt = Date()
        WidgetCenter.shared.reloadTimelines(ofKind: "home")
    }

    private var routes: [String: Route] = [:]
    func route(_ from: String, _ to: String, _ city: String) async throws -> Route {
        let key = city + "|" + from + "|" + to
        if let kept = routes[key] { return kept }
        #if DEBUG
        if demoing { return Route(Demo.route) }
        #endif
        let got = Route(try await Relay.call("/api/map", ["from": from, "to": to, "city": city])["map"] as? [String: Any] ?? [:])
        if got.state == "ready" { routes[key] = got }
        return got
    }

    #if DEBUG
    /// Made-up transfers, for pictures.
    func demo() {
        guard !demoing else { return }
        demoing = true
        paired = true
        take(Demo.state(automation: ProcessInfo.processInfo.arguments.contains { $0 == "-auto" || $0 == "-work" }), Demo.list())
        lastCheck = Date()
        if ProcessInfo.processInfo.arguments.contains("-off") { shifts = [Shift(start: Date().addingTimeInterval(15 * 3600), end: Date().addingTimeInterval(23 * 3600))] } else { shiftEnd = Date().addingTimeInterval(6 * 3600) }
        fresh = ["101"]
        if ProcessInfo.processInfo.arguments.contains("-out") { outs = Demo.outs.map { Out($0) }; sending = true }
    }
    #endif
}
