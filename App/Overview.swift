// The Overview: every city with something open, most urgent first. The numbers are the ones of the PC's Overview page.
import SwiftUI

struct Board {
    struct Hour: Identifiable { var id = 0, open = 0; var free: Int?; var assigned = 0; var blocked = false, reason = "", review = "" }
    struct Ride: Identifiable { var id = "", label = "", partner = "", clock = "", done = ""; var due: Date?; var booking = false }
    struct Event: Identifiable { var id = "", name = "", dates = "", gravity = "", words = ""; var today = false, high = false }
    struct City: Identifiable {
        var id = "", name = "", manager = "", efficiency = ""
        var rides: [Ride] = [], events: [Event] = [], hours: [Hour] = []
        var nads = 0, assigned: Int?
        var now: Int? // the hour in the city: -1 its day has not started, 24 it is over
        var open: Int { rides.count }
        var booking: Int { rides.filter(\.booking).count }
        var next: Date? { rides.first?.due }
        var nextBooking: Date? { rides.first(where: \.booking)?.due }
        var near: Bool { nextBooking.map { $0.timeIntervalSinceNow < 180 * 60 } ?? false }
        /// 5 or more open, a cancelled one, or a Booking.com pickup in under 3 hours
        var urgent: Bool { open >= 5 || nads > 0 || near }
        var blocked: [Int] { hours.filter(\.blocked).map(\.id) }
    }
    var cities: [City] = []
    var read: Date?

    static func plain(_ s: String) -> String { String(s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en")).lowercased().unicodeScalars.filter { ("a"..."z").contains($0) || ("0"..."9").contains($0) }.map(Character.init)) }
    private static let days: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = Calendar(identifier: .gregorian); f.dateFormat = "yyyy-MM-dd"; return f }()

    init() {}
    /// parts: what the PC sent; skew: this device's clock minus the box's, in ms
    init(_ parts: [String: Any], tomorrow: Bool, skew: Double = 0) {
        let calendar = Calendar.current, now = Date(), date = Board.days.string(from: calendar.date(byAdding: .day, value: tomorrow ? 1 : 0, to: now)!)
        let today = Board.days.string(from: now), week = Board.days.string(from: calendar.date(byAdding: .day, value: tomorrow ? 8 : 7, to: now)!)
        let moment: (Any?) -> Date? = { number($0).map { Date(timeIntervalSince1970: ($0 + skew) / 1000) } }
        let steps = parts["tr"] as? [String: Any] ?? [:], at = parts["at"] as? [String: Any] ?? [:]
        read = moment(at["list"])
        let known = (parts["cities"] as? [[String: Any]] ?? []).map { (id: text($0["id"]), name: text($0["name"]), plain: Board.plain(text($0["name"]))) }
        func key(_ name: String) -> String {
            let n = Board.plain(name)
            return known.filter { !$0.plain.isEmpty && n.hasPrefix($0.plain) }.max { $0.plain.count < $1.plain.count }?.id ?? "em:" + n
        }
        var map: [String: City] = [:]
        for one in known { map[one.id] = City(id: one.id, name: one.name) }

        for row in parts["rows"] as? [[String: Any]] ?? [] where text(row["date"]) == date {
            let id = text(row["id"]), step = steps[id] as? [String: Any]
            if let step, truth(step["assigned"]) || truth(step["cancelled"]), (number(step["at"]) ?? 0) > (number(at["list"]) ?? 0) { continue } // taken since the list was read
            let city = text(row["c"]), k = key(city), partner = text(row["p"])
            map[k, default: City(id: k, name: city)].rides.append(Ride(id: id, label: text(row["l"]), partner: partner, clock: text(row["t"]), done: Board.done(step), due: moment(row["due"]), booking: partner.lowercased().hasPrefix("booking")))
        }
        for (_, value) in parts["left"] as? [String: Any] ?? [:] {
            guard let x = value as? [String: Any], text(x["r"]) == "nad", text(x["date"]) == date, text(x["day"]) == today else { continue }
            let k = key(text(x["c"]))
            map[k, default: City(id: k, name: text(x["c"]))].nads += 1
        }
        for e in parts["events"] as? [[String: Any]] ?? [] {
            let from = text(e["from"]), to = text(e["to"]), k = text(e["city"]).isEmpty ? key(text(e["dest"])) : text(e["city"])
            guard to >= date, from <= week, map[k] != nil else { continue }
            let gravity = text(e["gravity"]), supply = number(e["supply"]).map { "supply \(Int($0))%" } ?? ""
            map[k]!.events.append(Event(id: from + text(e["name"]), name: text(e["name"]), dates: Board.day(from) + (to == from ? "" : " to " + Board.day(to)), gravity: gravity, words: [text(e["type"]), supply].filter { !$0.isEmpty }.joined(separator: " · "),
                                        today: from <= date, high: gravity.range(of: "high|critical", options: [.regularExpression, .caseInsensitive]) != nil))
        }
        let name: (Any?) -> String = { let s = text($0).trimmingCharacters(in: .whitespaces); return s.count < 2 || s.contains("#") || s.lowercased() == "n/a" ? "" : s }
        for e in parts["em"] as? [[String: Any]] ?? [] {
            let k = text(e["city"]).isEmpty ? key(text(e["dest"])) : text(e["city"])
            guard map[k] != nil, map[k]!.manager.isEmpty else { continue }
            map[k]!.manager = name(e["cm"]); map[k]!.efficiency = name(e["eff"])
        }
        // the city's own clock: milliseconds to add to UTC, kept by the city's name
        var clocks: [String: Double] = [:]
        for (k, value) in parts["off"] as? [String: Any] ?? [:] { if let ms = number(value) { clocks[k.hasPrefix("n:") ? key(String(k.dropFirst(2))) : k] = ms } }
        let blocks = parts["blocks"] as? [[String: Any]] ?? [], crm = parts["crm"] as? [String: Any] ?? [:]
        let utc: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyy-MM-dd HH"; return f }()

        for k in Array(map.keys) {
            var city = map[k]!
            city.rides.sort { ($0.due ?? .distantFuture, $0.id) < ($1.due ?? .distantFuture, $1.id) }
            city.events.sort { ($0.today ? 0 : 1, $0.high ? 0 : 1, $0.id) < ($1.today ? 0 : 1, $1.high ? 0 : 1, $1.id) }
            if let ms = clocks[k] {
                let here = utc.string(from: now.addingTimeInterval(ms / 1000)), day = String(here.prefix(10))
                city.now = day < date ? -1 : day > date ? 24 : Int(here.suffix(2))
            }
            let its = crm[k] as? [String: Any], day = (its?["days"] as? [String: Any])?[date] as? [String: Any]
            if let read = moment(its?["live"]), read > calendar.startOfDay(for: now), let hours = day?["hours"] as? [[String: Any]], !hours.isEmpty {
                let timed = city.rides.allSatisfy { !$0.clock.isEmpty }
                city.assigned = hours.reduce(0) { $0 + Int(number($1["as"]) ?? 0) }
                city.hours = (0..<24).map { h in
                    let y = hours.first { number($0["h"]) == Double(h) }
                    let open = timed ? city.rides.filter { Int($0.clock.prefix(2)) == h }.count : Int(number(y?["un"]) ?? 0)
                    var one = Hour(id: h, open: open, free: number(y?["adj"]).map(Int.init), assigned: Int(number(y?["as"]) ?? 0), blocked: number(y?["blk"]) == 1)
                    let hour = date + String(format: " %02d", h)
                    if one.blocked, let b = blocks.first(where: { text($0["city"]) == k && text($0["from"]) < hour + ":59" && text($0["to"]) > hour + ":00" }) {
                        one.reason = [text(b["why"]), text(b["by"]).isEmpty ? "" : "set by " + text(b["by"])].filter { !$0.isEmpty }.joined(separator: ", ")
                    }
                    let ahead = tomorrow ? city.now != 24 : city.now.map { h > $0 } ?? false
                    if ahead, let free = one.free {
                        if one.blocked, free >= 2, free >= 2 * open { one.review = "Drivers are free, so the block may not be needed" }
                        if !one.blocked, open > 0, free < open { one.review = "Short of drivers and not blocked" }
                    }
                    return one
                }
            }
            map[k] = city
        }
        // most urgent first: Booking.com with a near pickup, then the ones cancelled for no driver, then how many are open
        let limit = now.addingTimeInterval((tomorrow ? 1440 : 360) * 60)
        func order(_ c: City) -> (Int, Double, Int, Int, Date, String) {
            let tier = (c.nextBooking ?? .distantFuture) < limit ? 0 : c.nads > 0 ? 1 : 2
            return (tier, tier == 0 ? c.nextBooking!.timeIntervalSince1970 : 0, -c.nads, -c.open, c.next ?? .distantFuture, c.name)
        }
        cities = map.values.filter { $0.open > 0 || $0.nads > 0 }.sorted { order($0) < order($1) }
    }

    private static func truth(_ value: Any?) -> Bool { value is [String: Any] || (value as? NSNumber)?.boolValue ?? false }
    private func truth(_ value: Any?) -> Bool { Board.truth(value) }
    static func day(_ iso: String) -> String { days.date(from: iso).map { $0.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) } ?? iso }
    static func hours(_ list: [Int]) -> String {
        var runs: [(Int, Int)] = []
        for h in list.sorted() { if let last = runs.last, h == last.1 + 1 { runs[runs.count - 1].1 = h } else { runs.append((h, h)) } }
        return runs.map { String(format: "%02d:00", $0.0) + ($0.0 == $0.1 ? "" : String(format: " to %02d:00", $0.1)) }.joined(separator: ", ")
    }
    private static func done(_ t: [String: Any]?) -> String {
        guard let t else { return "reading…" }
        guard let s = t["steps"] as? [String: Any] else { return "not read" }
        var out: [String] = []
        if s["em"] != nil { out.append("EM") }
        if let raise = s["raise"] as? [String: Any] { out.append("raised" + (number(raise["pct"]).map { " +\(Int($0))%" } ?? "") + (truth(raise["tc"]) ? " (DC = TC)" : "")) }
        if s["group"] != nil { out.append("BC and Group") } else if s["bc"] != nil { out.append("BC") }
        for (key, name) in [("best", "best drivers"), ("suggested", "suggested"), ("companies", "companies"), ("final", "Final BC")] where s[key] != nil { out.append(name) }
        return out.isEmpty ? "nothing yet" : out.joined(separator: ", ")
    }
}

struct OverviewView: View {
    @Binding var tab: Int
    @AppStorage("overviewWorld") private var world = false

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $world) { Text("Cities").tag(false); Text("World").tag(true) }.pickerStyle(.segmented).frame(maxWidth: 420).padding(.horizontal, 12).padding(.top, 8)
            if world { WorldView() } else { CitiesView(tab: $tab) }
        }
        #if DEBUG
        .onAppear { let args = ProcessInfo.processInfo.arguments; if args.contains("-demo") || args.contains("-overview") { world = false } else if args.contains(where: { $0.hasPrefix("-world") }) { world = true } }
        #endif
    }
}

/// The cities with something open, from the PC
struct CitiesView: View {
    @Binding var tab: Int
    @EnvironmentObject private var w: Watcher
    @Environment(\.scenePhase) private var phase
    @State private var tomorrow = false
    @State private var parts: [String: Any] = [:]
    @State private var board = Board()
    @State private var opened: String?
    @State private var all = false
    @State private var have = 0.0
    @State private var state = "Opening the Overview on the PC…"
    @State private var began = Date()
    @State private var built = Date.distantPast
    @State private var refresh = false

    private var shown: [Board.City] {
        let urgent = board.cities.filter(\.urgent)
        return all || urgent.isEmpty ? board.cities : urgent
    }
    private func sum(_ part: (Board.City) -> Int) -> Int { board.cities.reduce(0) { $0 + part($1) } }

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Picker("", selection: $tomorrow) { Text("Today").tag(false); Text("Tomorrow").tag(true) }.pickerStyle(.segmented).frame(maxWidth: 260)
                        Spacer(minLength: 8)
                        if let read = board.read { Text("updated \(clock(read))").font(.footnote).foregroundStyle(Color.soft).lineLimit(1) }
                        Button("Refresh", systemImage: "arrow.clockwise") { refresh = true }.labelStyle(.iconOnly).padding(8).disabled(refresh)
                    }
                    if !state.isEmpty { Text(state).font(.footnote).foregroundStyle(Color.amber) }
                    if board.read != nil {
                        HStack(spacing: 8) { big(sum(\.open), "unassigned", .white); big(sum(\.booking), "Booking.com", Color(hex: 0xFF8A80)); big(sum(\.nads), "NAD", .amber) }
                        if board.cities.isEmpty { Text("Nothing unassigned.").foregroundStyle(Color.soft) }
                        columns(geo.size.width >= 900 ? 2 : 1)
                        if shown.count < board.cities.count || all { Button(all ? "Only the ones that need you" : "Show all \(board.cities.count) cities") { withAnimation(.snappy) { all.toggle() } }.foregroundStyle(Color(hex: 0x52C2FF)).padding(.vertical, 6) }
                        legend
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 10).frame(maxWidth: 1240).frame(maxWidth: .infinity)
            }
        }
        .onChange(of: tomorrow) { opened = nil; build() }
        .task(id: phase) { if phase == .active { await follow() } }
    }

    private func columns(_ count: Int) -> some View {
        HStack(alignment: .top, spacing: 10) {
            ForEach(0..<count, id: \.self) { side in
                VStack(spacing: 10) { ForEach(shown.indices.filter { $0 % count == side }, id: \.self) { CityCard(city: shown[$0], open: opened == shown[$0].id, toggle: toggle) { id in if w.wide == true { tab = 0 }; w.open = id } } }.frame(maxWidth: .infinity)
            }
        }
    }
    private func toggle(_ id: String) { withAnimation(.snappy) { opened = opened == id ? nil : id } }
    private func big(_ n: Int, _ name: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("\(n)").font(.system(size: 24, weight: .bold).monospacedDigit()).foregroundStyle(n > 0 ? color : .soft)
            Text(name).font(.system(size: 12)).foregroundStyle(Color.soft)
        }
        .padding(.horizontal, 12).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.panel, in: RoundedRectangle(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.edge))
    }
    private var legend: some View {
        Flow(spacing: 12) {
            mark(HourCell.short, "fewer drivers than unassigned"); mark(HourCell.tight, "just enough drivers"); mark(HourCell.shut, "blocked"); mark(.clear, "now, in the city’s time", ring: true)
        }
        .font(.system(size: 11.5)).foregroundStyle(Color.soft)
    }
    private func mark(_ color: Color, _ words: String, ring: Bool = false) -> some View {
        HStack(spacing: 5) { RoundedRectangle(cornerRadius: 3).fill(color).stroke(ring ? Color.white : .clear, lineWidth: 1.5).frame(width: 11, height: 11); Text(words) }
    }

    // MARK: reading

    /// Asks while this page is open, as the PC's Overview only sends then
    private func follow() async {
        #if DEBUG
        if w.demoing { parts = Demo.overview; state = ""; build(); opened = board.cities.first?.id; return }
        #endif
        began = Date()
        while !Task.isCancelled {
            await get()
            try? await Task.sleep(for: .seconds(2.5))
        }
    }
    private func get() async {
        let asks: [[String: Any]] = refresh ? [["k": "refresh"]] : []
        do {
            let got = try await Relay.call("/api/overview-get", ["have": have, "day": tomorrow ? "tomorrow" : "today", "sel": opened ?? "", "asks": asks])
            refresh = false
            let new = got["parts"] as? [String: Any] ?? [:]
            let version = number(got["v"]) ?? 0
            if version < have { parts = [:] } // the box started again
            have = version
            parts.merge(new) { $1 }
            if !new.isEmpty || Date().timeIntervalSince(built) > 20 { build() }
            let away = number(got["pcAge"]).map { $0 > 45000 } ?? true
            state = !away ? (board.read == nil ? "The PC is reading the list…" : "") : Date().timeIntervalSince(began) < 60 ? "Opening the Overview on the PC…" : "The PC is not sending it. Its Chrome has to be on, with the CRM open."
        } catch is CancellationError {} catch { if !Task.isCancelled { state = error.localizedDescription } }
    }
    private func build() { built = Date(); board = Board(parts, tomorrow: tomorrow) }
}

struct HourCell: View {
    static let short = Color(hex: 0x8B3A3F), tight = Color(hex: 0x7A5A25), shut = Color(hex: 0x4A5361)
    let hour: Board.Hour
    var past = false, now = false, chosen = false
    private var fill: Color {
        if hour.open > 0, let free = hour.free { if free < hour.open { return Self.short }; if free < 2 * hour.open { return Self.tight } }
        return hour.blocked ? Self.shut : Color(hex: 0x1D1D21)
    }
    var body: some View {
        RoundedRectangle(cornerRadius: 4).fill(fill)
            .overlay { if hour.blocked, fill != Self.shut { RoundedRectangle(cornerRadius: 4).stroke(Self.shut, lineWidth: 2) } }
            .overlay { if hour.open > 0 { Text("\(hour.open)").font(.system(size: 11, weight: .bold).monospacedDigit()).minimumScaleFactor(0.7) } }
            .overlay { if now || chosen { RoundedRectangle(cornerRadius: 4).stroke(chosen ? Color.mint2 : .white, lineWidth: 1.5) } }
            .overlay(alignment: .topTrailing) { if !hour.review.isEmpty { Circle().fill(Color.amber).frame(width: 5, height: 5).offset(x: 1.5, y: -1.5) } }
            .opacity(past ? 0.35 : 1)
    }
}

struct CityCard: View {
    let city: Board.City
    let open: Bool
    var toggle: (String) -> Void
    var show: (String) -> Void
    @EnvironmentObject private var w: Watcher
    @State private var hour: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Button { toggle(city.id) } label: { head.contentShape(Rectangle()) }.buttonStyle(.plain)
            if !city.hours.isEmpty { strip }
            if open {
                if let hour, let one = city.hours[safe: hour] { about(one) }
                details.transition(.opacity)
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.panel, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(open ? Color.mint2.opacity(0.45) : .edge))
    }

    private var head: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(city.name).font(.system(size: 17, weight: .bold)).lineLimit(1).minimumScaleFactor(0.8)
                let event = city.events.first(where: \.today)?.name ?? ""
                if !city.manager.isEmpty || !event.isEmpty {
                    HStack(spacing: 5) {
                        if !city.manager.isEmpty { Text(city.manager).foregroundStyle(Color.soft) }
                        if !event.isEmpty { Text(event).foregroundStyle(Color.amber) }
                    }
                    .font(.system(size: 12.5)).lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            if city.booking > 0 { Text("\(city.booking) B.com").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(hex: 0xFF8A80)) }
            if city.nads > 0 { Text("\(city.nads) NAD").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.amber) }
            Text("\(city.open)").font(.system(size: 20, weight: .bold).monospacedDigit())
            Text(city.next.map { $0 > Date() ? hours($0) : "past" } ?? "").font(.system(size: 13).monospacedDigit()).foregroundStyle(city.near ? Color.warm : .soft).frame(minWidth: 54, alignment: .trailing)
            Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.soft).rotationEffect(.degrees(open ? 180 : 0))
        }
    }

    /// The day in two rows of 12 hours, so that every hour can be read and pressed
    private var strip: some View {
        VStack(spacing: 4) {
            ForEach([0, 12], id: \.self) { from in
                HStack(spacing: 4) {
                    Text(String(format: "%02d", from)).font(.system(size: 10).monospacedDigit()).foregroundStyle(Color.soft).frame(width: 15, alignment: .leading)
                    ForEach(city.hours[from..<(from + 12)]) { one in
                        HourCell(hour: one, past: city.now.map { one.id < $0 } ?? false, now: city.now == one.id, chosen: open && hour == one.id).frame(height: 24)
                            .contentShape(Rectangle()).onTapGesture { hour = hour == one.id && open ? nil : one.id; if !open { toggle(city.id) } }
                            .accessibilityLabel(String(format: "%02d:00, %d unassigned", one.id, one.open))
                    }
                }
            }
        }
    }

    private func about(_ one: Board.Hour) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(String(format: "%02d:00", one.id) + (one.blocked ? ", blocked" : "")).fontWeight(.bold)
            Text("\(one.open) unassigned, \(one.assigned) assigned" + (one.free.map { ", \($0) \($0 == 1 ? "driver" : "drivers") available" } ?? "")).foregroundStyle(Color.soft)
            if !one.reason.isEmpty { Text(one.reason).foregroundStyle(Color.soft) }
            if !one.review.isEmpty { Text(one.review).foregroundStyle(Color.amber) }
        }
        .font(.system(size: 13)).padding(10).frame(maxWidth: .infinity, alignment: .leading).background(Color.raised, in: RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder private var details: some View {
        let facts = [city.assigned.map { "\($0) assigned" } ?? "", city.blocked.isEmpty ? "" : "blocked " + Board.hours(city.blocked), city.efficiency.isEmpty ? "" : "efficiency " + city.efficiency].filter { !$0.isEmpty }
        if !facts.isEmpty { Text(facts.joined(separator: " · ")).font(.system(size: 13)).foregroundStyle(Color.soft) }
        ForEach(city.events) { one in
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) { Text(one.name).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Color.amber); if !one.gravity.isEmpty { Text(one.gravity).font(.system(size: 11, weight: .bold)).padding(.horizontal, 6).padding(.vertical, 1).background(one.high ? HourCell.short : .edge, in: Capsule()) } }
                Text([one.dates, one.words].filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: 12.5)).foregroundStyle(Color.soft)
            }
        }
        ForEach(city.rides) { ride in
            let here = w.row(ride.id) != nil
            Button { show(ride.id) } label: {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(ride.clock).font(.system(size: 14, weight: .semibold).monospacedDigit()).frame(width: 44, alignment: .leading)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(ride.partner.isEmpty ? ride.label : ride.partner).font(.system(size: 14)).lineLimit(1).foregroundStyle(ride.booking ? Color(hex: 0xFF8A80) : .white)
                        Text(ride.done).font(.system(size: 12.5)).foregroundStyle(Color.soft)
                    }
                    Spacer(minLength: 4)
                    Text(ride.due.map { $0 > Date() ? hours($0) : "past" } ?? "").font(.system(size: 13).monospacedDigit()).foregroundStyle(Color.soft)
                    if here { Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.soft) }
                }
                .padding(.vertical, 5).contentShape(Rectangle())
            }
            .buttonStyle(.plain).allowsHitTesting(here)
        }
    }
}
