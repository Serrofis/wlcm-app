// Booking.com's own cancel, the Hub's warning, and the settings of wlcm on the PC: the same words and commands as the current app.
import SwiftUI

// MARK: Booking.com, cancelled by itself at 2:02 (Tomorrow 24:02) before pickup

struct Late: Equatable {
    var minutes = 0, state = "", why = "", can = false
    var at: Date?
    /// "at 15:58", "tomorrow at 00:58", in Athens
    var mark: String {
        guard let at else { return "at " + left }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Late.athens
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: Date()), to: calendar.startOfDay(for: at)).day ?? 0
        let format = Date.FormatStyle(locale: Locale(identifier: "en_GB"), timeZone: Late.athens)
        let word = days == 0 ? "" : days == 1 ? "tomorrow " : days == -1 ? "yesterday " : at.formatted(format.weekday(.abbreviated)) + " "
        return word + "at " + at.formatted(format.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
    }
    var left: String { minutes == 1442 ? "24:02" : "2:02" }
    var on: Bool { state == "on" || state == "run" }
    static let athens = TimeZone(identifier: "Europe/Athens") ?? .current
}

struct LateLine: View {
    let row: Row
    let late: Late
    var full = false // on the transfer's page: the choice stays open
    @EnvironmentObject private var w: Watcher
    @State private var open = false
    @State private var sure = false

    var body: some View {
        let sent = w.lateSent[row.id], on = sent ?? late.on, no = sent.map { !$0 } ?? (late.state == "no")
        let bad = !on && !no && ["missed", "failed"].contains(late.state)
        if late.state == "done" { Text("Cancelled " + late.mark).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.soft).frame(maxWidth: .infinity, alignment: .leading) } else if (late.can || on || bad) && (full || !no) {
            VStack(alignment: .leading, spacing: 4) {
                if bad { Text("NOT cancelled by itself" + (late.why.isEmpty ? "" : ": " + late.why)).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.warm) }
                if on, late.state != "run", !full, !open {
                    Button { open = true } label: { Label("Cancels " + late.mark, systemImage: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Color.warm) }.buttonStyle(.plain)
                } else if late.can || on {
                    HStack(spacing: 7) {
                        Text(late.state == "run" ? "Cancelling now" : "Cancel " + late.mark + "?").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Color.soft).lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                        choice("Yes", on, .warm) { if !on { sure = true } else { open = false } }
                        choice("No", no, .mint2) { open = false; if !no { Task { await w.late(row, false) } } }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .confirmationDialog("Cancel \(row.city) by itself \(late.mark)?", isPresented: $sure, titleVisibility: .visible) {
                Button("Yes, cancel \(late.mark)", role: .destructive) { open = false; Task { await w.late(row, true) } }
                Button("Back", role: .cancel) {}
            } message: { Text("If it is still unassigned \(late.mark) Athens time (\(late.left) before pickup), wlcm cancels it as No Available driver. Until then you can change it to No.") }
        }
    }
    private func choice(_ text: String, _ on: Bool, _ color: Color, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text).font(.system(size: 13, weight: .bold)).frame(minWidth: 46, minHeight: 32).foregroundStyle(on ? Color.black : .white)
                .background(on ? color : Color.edge, in: Capsule()).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: the Hub's warning before a Broadcast

struct HubWarning: Equatable, Identifiable {
    var id = "", name = "", lines: [String] = [], orders: [String] = []
    var marked = 0, total = 0, canLeave = false
    var until: Date?
    init?(_ value: Any?, skew: Double) {
        guard let d = value as? [String: Any], !text(d["id"]).isEmpty else { return nil }
        id = text(d["id"]); name = text(d["name"])
        lines = (d["lines"] as? [Any] ?? []).map { text($0) }; orders = (d["orders"] as? [Any] ?? []).map { text($0) }
        marked = Int(number(d["marked"]) ?? 0); total = Int(number(d["total"]) ?? 0)
        canLeave = (d["canLeave"] as? NSNumber)?.boolValue ?? false
        until = number(d["until"]).map { Date(timeIntervalSince1970: ($0 + skew) / 1000) }
    }
}

struct HubWarningBox: View {
    let one: HubWarning
    @EnvironmentObject private var w: Watcher
    var body: some View {
        Panel {
            Label("Hub Broadcast · " + one.name, systemImage: "exclamationmark.triangle.fill").font(.headline).foregroundStyle(Color.amber)
            Text("The Hub warns that this broadcast will undo what the CRM is doing on some of these rides:").font(.subheadline)
            ForEach(one.lines, id: \.self) { Text("• " + $0).font(.footnote).foregroundStyle(Color.soft) }
            if !one.orders.isEmpty { Text(one.orders.joined(separator: ", ") + (one.marked > one.orders.count ? " + \(one.marked - one.orders.count) more" : "")).font(.footnote).foregroundStyle(Color.soft) }
            if one.canLeave { Button((one.marked == 1 ? "Leave that one out, broadcast " : "Leave those \(one.marked) out, broadcast ") + "\(one.total - one.marked)") { answer("leave") }.buttonStyle(Key(fill: .mint2, ink: .black)) }
            HStack { Button("Broadcast all \(one.total)") { answer("go") }.buttonStyle(Key()); Button("Stop") { answer("stop") }.buttonStyle(Key()) }
            if let until = one.until {
                TimelineView(.periodic(from: .now, by: 1)) { time in
                    Text("No answer in \(max(0, Int(until.timeIntervalSince(time.date).rounded(.up)))) s: " + (one.canLeave ? "those are left out and the rest is broadcast." : "the run stops, nothing is broadcast.")).font(.footnote.monospacedDigit()).foregroundStyle(Color.soft)
                }
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.amber.opacity(0.7)))
    }
    private func answer(_ value: String) { Task { await w.hubAnswer(one.id, value) } }
}

// MARK: the settings

struct Settings: Equatable {
    var today: [String: Bool] = [:], tomorrow: [String: Bool] = [:] // the automations' switches
    var minutes = 0, pace = 0, messages = 0, lastHour = 0
    var leftAlone: [String] = []
    var groups = "", people = "", wholeCity: Bool?, refresh: Bool?
    init() {}
    init(_ s: [String: Any]) {
        let ta = s["ta"] as? [String: Any] ?? [:], tn = s["tn"] as? [String: Any] ?? [:], set = ta["set"] as? [String: Any] ?? [:]
        let flags: (Any?) -> [String: Bool] = { ($0 as? [String: Any] ?? [:]).compactMapValues { ($0 as? NSNumber)?.boolValue } }
        today = flags(ta["sw"]); tomorrow = flags(tn["sw"])
        minutes = Int(number(set["mins"]) ?? 0); pace = Int(number(set["pace"]) ?? 0); messages = Int(number(set["msgs"]) ?? 0)
        lastHour = Int(number(ta["msgs"]) ?? 0)
        leftAlone = (ta["left"] as? [Any] ?? []).map { text($0) }
        if s["waVia"] != nil, let sends = (s["waGrp"] as? NSNumber)?.boolValue { groups = text(s["waVia"]) == "phone" ? "phone" : sends ? "auto" : "hand" }
        people = text(s["waPeople"])
        wholeCity = (s["sugCity"] as? NSNumber)?.boolValue
        refresh = ((s["refresh"] as? [String: Any])?["on"] as? NSNumber)?.boolValue
    }
}

struct SettingsList: View {
    @EnvironmentObject private var w: Watcher
    private static let todays = [
        ("acoff", "A/C off", "When less than 60 minutes are left on a transfer’s AutoCancel, it is turned off. Not at Final BC time"),
        ("acon", "A/C back on", "Turned on again 5 minutes after its timer on the A/C Off list ends"),
        ("autobcg", "BC & Group", "City by city, the nearest pickup first: EM tag if it is missing, broadcast, one message to the city group. No best drivers"),
        ("autofinal", "Final BC", "At its Final BC time: A/C on, the final broadcast, one message to the city group"),
        ("finaldctc", "Booking.com: DC = TC at Final BC", "When the driver cost is below the traveler cost, it goes up to it right before the final broadcast"),
        ("latebk", "Late Booking.com", "Booked less than 3 hours before pickup: straight to Final BC with DC = TC. Still unassigned at 2:02 to pickup it is cancelled, at 2:01 if the final is not out yet")]
    private static let tomorrows = [
        ("tmrbcg", "BC & Group", "City by city, most transfers first: EM tag if it is missing, broadcast, one message to the city group"),
        ("tmrbest", "Best drivers", "After BC & Group the Hub asks the best drivers. Nothing goes through WhatsApp. Only for a transfer that is in the Hub")]

    var body: some View {
        let s = w.settings
        if !w.pcOn { Section("wlcm on the PC") { Text("The PC is not connected, so its settings cannot be changed now.").foregroundStyle(Color.soft) } } else {
            if !s.today.isEmpty { Section("Today’s automation") { ForEach(Self.todays.filter { s.today[$0.0] != nil }, id: \.0) { flag($0, s.today) } } }
            if !s.tomorrow.isEmpty { Section("Tomorrow’s automation") { ForEach(Self.tomorrows.filter { s.tomorrow[$0.0] != nil }, id: \.0) { flag($0, s.tomorrow) } } }
            if s.minutes > 0 {
                Section {
                    choice("Stops by itself after", "mins", s.minutes, [30, 60, 120]) { $0 == 30 ? "30 minutes" : $0 == 60 ? "1 hour" : "\($0 / 60) hours" }
                    if s.pace > 0 { choice("Countdown before each step", "pace", s.pace, [5, 10, 20, 30]) { "\($0) s" } }
                    choice("Group messages in an hour", "msgs", s.messages, Array(Set([5, 10, 15, 20, 30, 45, 60, 90, 120, s.messages])).sorted()) { "\($0)" }
                    if let own = s.today["shiftstop"] { flag(("shiftstop", "Only during my shifts", "Both stop when your shift ends and do not start outside it. From your EM Shifts calendar"), ["shiftstop": own]) }
                    LabeledContent("Cities left alone", value: s.leftAlone.isEmpty ? "None" : s.leftAlone.joined(separator: ", "))
                } header: { Text("Both days") } footer: { Text("\(s.lastHour) group messages in the last hour. At the limit BC & Group waits, Final BC still goes. The cities left alone are changed on the PC.") }
            }
            Section("WhatsApp") {
                if !s.groups.isEmpty {
                    Picker("City group messages", selection: Binding(get: { w.wished["groups"] ?? s.groups }, set: { v in w.set("groups", v, ["item": v == "phone" ? "wavia" : "wagrp", "value": v != "hand"]) })) {
                        Text("PC sends").tag("auto"); Text("PC, I press Send").tag("hand"); Text("My phone").tag("phone")
                    }
                }
                if !s.people.isEmpty {
                    Picker("Suggested, Companies", selection: Binding(get: { w.wished["people"] ?? s.people }, set: { v in w.set("people", v, ["item": "wapeople", "value": v == "pc"]) })) {
                        Text("PC, I press Send").tag("pc"); Text("My phone").tag("phone")
                    }
                }
                if let all = s.wholeCity { toggle("Suggested and Companies: the whole city", "sugcity", all, ["item": "sugcity"]) }
            }
            Section("CRM page") {
                if let on = s.refresh { toggle("Refresh by itself", "refresh", on, ["item": "refresh"]) }
                Button("Refresh the CRM on the PC now") { w.set("reload", "", ["item": "reload", "value": true]) }
            }
        }
    }

    private func flag(_ one: (String, String, String), _ from: [String: Bool]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            toggle(one.1, one.0, from[one.0] ?? false, ["item": "ta", "key": one.0])
            Text(one.2).font(.footnote).foregroundStyle(Color.soft)
        }
    }
    private func toggle(_ title: String, _ key: String, _ on: Bool, _ command: [String: Any]) -> some View {
        Toggle(title, isOn: Binding(get: { w.wished[key].map { $0 == "1" } ?? on }, set: { now in w.set(key, now ? "1" : "0", command.merging(["value": now]) { $1 }) }))
    }
    private func choice(_ title: String, _ key: String, _ now: Int, _ all: [Int], _ name: @escaping (Int) -> String) -> some View {
        Picker(title, selection: Binding(get: { w.wished[key].flatMap(Int.init) ?? now }, set: { v in w.set(key, String(v), ["item": "ta", "key": key, "n": v]) })) { ForEach(all, id: \.self) { Text(name($0)).tag($0) } }
    }
}

// MARK: the Hub tab of the Quickbar

struct HubSteps: View {
    let row: Row
    let sent: (String?) -> Void // what went wrong, or nil
    @EnvironmentObject private var w: Watcher
    @State private var on: Set<String> = []
    @State private var percent = ""
    @State private var note = ""
    @State private var sure = false
    @State private var busy = false
    private static let all = [("tag", "Tag"), ("price_change", "Price"), ("remove_auto_c", "Remove A/C"), ("broadcast", "Broadcast"), ("group", "Group"), ("image", "Image"), ("enable_auto_c", "Enable A/C"), ("ask", "Ask best")]
    private var picked: [(String, String)] { Self.all.filter { on.contains($0.0) } }
    private var price: Double? { Double(percent.replacingOccurrences(of: ",", with: ".")).map { ($0 * 10).rounded() / 10 }.flatMap { (1...25).contains($0) ? $0 : nil } }

    var body: some View {
        Panel {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 8)], spacing: 8) {
                ForEach(Self.all, id: \.0) { one in
                    Button {
                        if on.contains(one.0) { on.remove(one.0) } else {
                            on.insert(one.0)
                            if one.0 == "broadcast" { on.formUnion(["remove_auto_c", "enable_auto_c"]) } // as on the PC
                        }
                    } label: {
                        Label(one.1, systemImage: on.contains(one.0) ? "checkmark.circle.fill" : "circle").font(.system(size: 14.5, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading).padding(.horizontal, 11)
                            .foregroundStyle(on.contains(one.0) ? Color.mint2 : .soft).background(on.contains(one.0) ? Color.mint2.opacity(0.12) : .raised, in: RoundedRectangle(cornerRadius: 11)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            if on.contains("price_change") { TextField("Price + % (1 to 25)", text: $percent).keyboardType(.decimalPad).padding(10).background(Color.raised, in: RoundedRectangle(cornerRadius: 10)) }
            TextField("Note (empty = what was done)", text: $note).padding(10).background(Color.raised, in: RoundedRectangle(cornerRadius: 10))
            Button(busy ? "Sending…" : "Run in Hub") { sure = true }.buttonStyle(Key(fill: .mint2, ink: .black))
                .disabled(busy || on.isEmpty || (on.contains("price_change") && price == nil)).opacity(on.isEmpty || (on.contains("price_change") && price == nil) ? 0.45 : 1)
        }
        .animation(.snappy(duration: 0.2), value: on)
        .onAppear { on = Set(w.hubKept); if row.noTag { on.insert("tag") } else { on.remove("tag") } }
        .confirmationDialog("Run in Hub for \(row.city)?", isPresented: $sure, titleVisibility: .visible) {
            Button("Yes, run") {
                busy = true
                Task { sent(await w.hubRun(row, picked.map(\.0), percent: on.contains("price_change") ? price ?? 0 : 0, note: String(note.prefix(200)))); busy = false }
            }
        } message: { Text(picked.map { $0.0 == "price_change" ? "Price +\((price ?? 0).formatted())%" : $0.1 }.joined(separator: " → ") + "\nThen one note through the CRM: " + (note.trimmingCharacters(in: .whitespaces).isEmpty ? "what was done" : note) + ".") }
    }
}

// MARK: the shift's numbers (status.sh, wlcm 1.8.137), in the place of the activity

struct ShiftNumbers: Equatable {
    struct Done: Equatable { var name = "", all = 0, auto = 0 }
    var start: Date?, end: Date?, next: [Date] = []
    var worked = 0, driver = 0, nobody = 0, other = 0, open = 0
    var done: [Done] = []
    var groups = 0, starts = 0, ran = 0.0, errors = 0

    init?(_ value: Any?, skew: Double) {
        guard let d = value as? [String: Any] else { return nil }
        let date: (Any?) -> Date? = { number($0).flatMap { $0 > 0 ? Date(timeIntervalSince1970: ($0 + skew) / 1000) : nil } }
        let whole: (Any?) -> Int = { Int(number($0) ?? 0) }
        next = (d["next"] as? [Any] ?? []).compactMap { date($0) }
        if let t = d["t"] as? [String: Any] {
            start = date(d["s"]); end = date(d["e"])
            worked = whole(t["n"]); driver = whole(t["a"]); nobody = whole(t["nad"]); other = whole(t["c"]); open = whole(t["o"])
        }
        done = (d["done"] as? [[Any]] ?? []).map { Done(name: text($0.first), all: $0.count > 1 ? whole($0[1]) : 0, auto: $0.count > 2 ? whole($0[2]) : 0) }
        groups = whole(d["groups"]); errors = whole(d["errs"])
        let run = d["run"] as? [String: Any] ?? [:]
        starts = whole(run["n"]); ran = (number(run["ms"]) ?? 0) / 1000
    }
}

struct ShiftBox: View {
    let shift: ShiftNumbers?
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if let s = shift, let start = s.start, let end = s.end {
                let now = Date()
                Text("\(day(start)) \(clock(start)) to \(clock(end))" + (now >= start && now < end ? ", \(long(end.timeIntervalSince(now))) left" : "")).fontWeight(.bold)
                // one bar for all of them: got a driver, no driver, another reason, still open
                GeometryReader { geo in
                    HStack(spacing: 2) {
                        ForEach(Array(parts(s).enumerated()), id: \.offset) { one in
                            if one.element.1 > 0 { RoundedRectangle(cornerRadius: 3).fill(one.element.2).frame(width: max(3, (geo.size.width - 6) * Double(one.element.1) / Double(max(1, s.worked)))) }
                        }
                    }
                }
                .frame(height: 8).padding(.vertical, 2)
                line("Transfers you worked on", "\(s.worked)", head: true)
                ForEach(Array(parts(s).enumerated()), id: \.offset) { one in
                    HStack(spacing: 7) { Circle().fill(one.element.2).frame(width: 7, height: 7); line(one.element.0, share(one.element.1, s.worked)) }
                }
                if !s.done.isEmpty || s.groups > 0 {
                    Grid(alignment: .trailing, horizontalSpacing: 18, verticalSpacing: 5) {
                        GridRow { Text("Done").frame(maxWidth: .infinity, alignment: .leading); Text("all"); Text("automation") }.foregroundStyle(Color.soft)
                        ForEach(Array(s.done.enumerated()), id: \.offset) { one in
                            GridRow { Text(one.element.name).frame(maxWidth: .infinity, alignment: .leading); Text("\(one.element.all)"); Text(one.element.auto > 0 ? "\(one.element.auto)" : "") }
                        }
                        if s.groups > 0 { GridRow { Text("Group messages sent").frame(maxWidth: .infinity, alignment: .leading); Text("\(s.groups)"); Text("") } }
                    }
                    .padding(.top, 5)
                }
                Text(s.starts > 0 ? "The automations were started \(s.starts) time\(s.starts == 1 ? "" : "s") and ran \(long(s.ran))." : "The automations were not started.").foregroundStyle(Color.soft).padding(.top, 3)
                if s.errors > 0 { Text("\(s.errors) thing\(s.errors == 1 ? "" : "s") went wrong, listed under Shift on the PC.").foregroundStyle(Color.warm) }
            } else { Text(shift?.next.isEmpty == false ? "No shift in your calendar yet." : "No shift numbers yet. The PC needs wlcm 1.8.137, with the CRM open.").foregroundStyle(Color.soft) }
            if let s = shift, s.next.count > 1, s.end.map({ $0 <= Date() }) ?? true { Text("Next shift: \(day(s.next[0]).lowercased()) \(clock(s.next[0])) to \(clock(s.next[1]))").foregroundStyle(Color.soft) }
        }
        .font(.system(size: 13).monospacedDigit())
    }
    private func parts(_ s: ShiftNumbers) -> [(String, Int, Color)] {
        [("Got a driver", s.driver, Color(hex: 0x2FBF71)), ("Cancelled, no driver", s.nobody, Color(hex: 0xFF6B6B)), ("Cancelled for another reason", s.other, Color(hex: 0x7A858C)), ("Still open", s.open, Color(hex: 0xFFC94D))]
    }
    private func line(_ name: String, _ value: String, head: Bool = false) -> some View {
        HStack { Text(name).fontWeight(head ? .semibold : .regular); Spacer(); Text(value).fontWeight(.semibold) }
    }
    private func share(_ n: Int, _ all: Int) -> String { "\(n)" + (all > 0 ? " (\(Int((Double(n) / Double(all) * 100).rounded()))%)" : "") }
    private func long(_ seconds: Double) -> String { let m = max(0, Int((seconds / 60).rounded())); return m < 60 ? "\(m) min" : String(format: "%dh %02dm", m / 60, m % 60) }
    private func day(_ date: Date) -> String {
        let c = Calendar.current
        return c.isDateInToday(date) ? "Today" : c.isDateInTomorrow(date) ? "Tomorrow" : c.isDateInYesterday(date) ? "Yesterday" : date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }
}
