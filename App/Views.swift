import SwiftUI
import UserNotifications

extension Color {
    static let ground = Color(hex: 0x09090B)
    static let panel = Color(hex: 0x111113)
    static let raised = Color(hex: 0x18181B)
    static let edge = Color(hex: 0x27272A)
}

struct Panel<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.panel, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.edge))
    }
}

struct Key: ButtonStyle {
    var fill = Color.edge
    var ink = Color.white
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 16, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75)
            .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 46)
            .background(fill, in: RoundedRectangle(cornerRadius: 13)).foregroundStyle(ink)
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
    static func act(_ action: String) -> Key { Key(fill: Act.color(action), ink: Color(hex: 0x06121F)) }
}

struct RootView: View {
    @EnvironmentObject private var w: Watcher
    var body: some View {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-cards") { CardsPicture() } else if args.contains("-pair") { PairView() } else {
            page.onAppear {
                if args.contains("-demo") || args.contains("-quickbar") { w.demo() }
                if args.contains("-quickbar") { w.target = "101" }
            }
        }
        #else
        page
        #endif
    }
    @ViewBuilder private var page: some View { if w.paired { MainView() } else { PairView() } }
}

struct PairView: View {
    @EnvironmentObject private var w: Watcher
    @State private var code = ""
    @State private var error: String?
    @State private var busy = false
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Pair with the PC").font(.system(size: 28, weight: .bold))
            Text("On the PC, open the wlcm settings and press “Pair a phone”. Type the 6 digits here.").foregroundStyle(Color.soft)
            TextField("000000", text: $code)
                .keyboardType(.numberPad).textContentType(.oneTimeCode).focused($typing)
                .font(.system(size: 34, weight: .bold).monospacedDigit()).multilineTextAlignment(.center)
                .padding(12).background(Color.raised, in: RoundedRectangle(cornerRadius: 14))
                .onChange(of: code) { _, now in code = String(now.filter(\.isNumber).prefix(6)) }
            if let error { Text(error).foregroundStyle(Color.warm) }
            Button(busy ? "Pairing…" : "Pair") {
                busy = true
                Task { error = await w.pair(code); busy = false }
            }
            .buttonStyle(Key(fill: .mint2, ink: .black)).disabled(code.count != 6 || busy).opacity(code.count == 6 ? 1 : 0.5)
            Spacer()
        }
        .padding(20).frame(maxWidth: 480).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.ground)
        .onAppear { typing = true }
    }
}

struct MainView: View {
    @EnvironmentObject private var w: Watcher
    @State private var sure: Need?
    @State private var testing = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    ShiftPanel()
                    if let text = w.problem { Text(text).foregroundStyle(Color.warm).frame(maxWidth: .infinity, alignment: .leading) }
                    if !w.pcOn { PcPanel() }
                    if let auto = w.auto {
                        Panel {
                            Text("Today’s automation").font(.subheadline.weight(.semibold)).foregroundStyle(Color.mint2)
                            Text(auto.now).font(.headline)
                            Text(auto.next).font(.subheadline).foregroundStyle(Color.soft)
                        }
                    }
                    needBox
                    list
                }
                .padding(14).frame(maxWidth: 760).frame(maxWidth: .infinity)
            }
            .background(Color.ground)
            .navigationTitle("Transfers").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Test") { testing = true } }
        }
        .sheet(isPresented: $testing) { TestView() }
        .onChange(of: w.target) { _, now in if now != nil { testing = false } }
        .sheet(item: Binding(get: { w.target.map(Item.init) }, set: { w.target = $0?.id })) { QuickbarView(id: $0.id) }
        .confirmationDialog(question, isPresented: Binding(get: { sure != nil }, set: { if !$0 { sure = nil } }), titleVisibility: .visible, presenting: sure) { need in
            Button("Yes, send") { Task { w.notice = await w.send(need.action, need.row.id, need.row.city) ?? "Sent to the PC: \(Act.name(need.action)) for \(need.row.city)" } }
        } message: { Text(Act.what($0.action)) }
        .alert(w.notice ?? "", isPresented: Binding(get: { w.notice != nil && w.target == nil }, set: { if !$0 { w.notice = nil } })) { Button("OK") {} }
    }

    struct Item: Identifiable { let id: String }

    private var question: String { sure.map { "\(Act.name($0.action)) for \($0.row.city)?" } ?? "" }

    @ViewBuilder private var needBox: some View {
        let all = w.needs
        if !all.isEmpty {
            Panel {
                Text(all.count == 1 ? "1 needs you" : "\(all.count) need you").font(.headline).foregroundStyle(Color.mint2)
                ForEach(all.prefix(4)) { need in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(need.row.city).font(.system(size: 17, weight: .bold)).lineLimit(1)
                            HStack(spacing: 4) {
                                Text(need.kind + ",").foregroundStyle(Color.soft)
                                Text(need.word).foregroundStyle(Color.amber)
                                if let end = need.deadline { Text(left(end)).foregroundStyle(Color.amber) }
                            }
                            .font(.system(size: 13)).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        .onTapGesture { w.target = need.row.id }
                        Button(Act.name(need.action)) { sure = need }.buttonStyle(Key.act(need.action)).frame(width: 128)
                    }
                }
                if all.count > 4 { Text("and \(all.count - 4) more in the list").font(.footnote).foregroundStyle(Color.soft) }
            }
        }
    }

    @ViewBuilder private var list: some View {
        HStack {
            Text("Today").font(.headline)
            Text("\(w.today.count)").foregroundStyle(Color.soft)
            Spacer()
        }
        .padding(.top, 6)
        if w.today.isEmpty { Text(w.lastCheck == nil ? "Reading the list…" : "Nothing on Today, or the PC shows other days.").foregroundStyle(Color.soft).frame(maxWidth: .infinity, alignment: .leading) }
        LazyVStack(spacing: 8) {
            ForEach(w.today) { row in RowView(row: row).onTapGesture { w.target = row.id } }
        }
    }
}

func left(_ end: Date) -> String {
    let minutes = max(0, Int(end.timeIntervalSinceNow / 60))
    return minutes < 60 ? "\(minutes) min" : String(format: "%d:%02d", minutes / 60, minutes % 60)
}

struct RowView: View {
    let row: Row
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.pickup.map(left) ?? "").font(.system(size: 17, weight: .bold).monospacedDigit())
                    .foregroundStyle([Color(hex: 0x71717A), Color(hex: 0xE0483E), Color(hex: 0xFF6B5E), .amber][safe: row.band] ?? .white)
                Text(row.time).font(.system(size: 13)).foregroundStyle(Color.soft)
            }
            .frame(width: 62, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(row.city).font(.system(size: 17, weight: .bold)).lineLimit(1)
                    Spacer(minLength: 6)
                    Text(row.price).font(.system(size: 14)).foregroundStyle(Color.soft).fixedSize()
                }
                Text([row.label, row.partner, row.car].filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: 14)).foregroundStyle(Color.soft).lineLimit(1)
                HStack(spacing: 6) {
                    if row.acOff { chip("A/C off", Color(hex: 0x6FD16F)) } else if let ac = row.ac { chip("A/C \(left(ac))", .amber) }
                    if row.noTag { chip("no tag", .warm) }
                    ForEach(Array(row.tags.prefix(3).enumerated()), id: \.offset) { chip($0.element, .soft) }
                }
            }
        }
        .padding(12).background(Color.panel, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.edge)).contentShape(Rectangle())
    }
    private func chip(_ text: String, _ color: Color) -> some View {
        Text(text).font(.system(size: 12, weight: .semibold)).lineLimit(1).padding(.horizontal, 7).padding(.vertical, 3)
            .background(color.opacity(0.14), in: Capsule()).foregroundStyle(color)
    }
}

extension Array { subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil } }

struct ShiftPanel: View {
    @EnvironmentObject private var w: Watcher
    @State private var end = ShiftPanel.soon
    @State private var stopping = false
    private static var soon: Date { // 8 hours from now, on a half hour
        let at = Date().addingTimeInterval(8 * 3600).timeIntervalSinceReferenceDate
        return Date(timeIntervalSinceReferenceDate: (at / 1800).rounded() * 1800)
    }

    var body: some View {
        Panel {
            if let until = w.shiftEnd {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("On shift until \(until.formatted(date: .omitted, time: .shortened))").font(.headline).foregroundStyle(Color.mint2)
                        if let at = w.lastCheck { Text("Last check \(at.formatted(date: .omitted, time: .standard))").font(.footnote.monospacedDigit()).foregroundStyle(Color.soft) }
                    }
                    Spacer()
                    Button("End") { stopping = true }.buttonStyle(Key()).frame(width: 80)
                }
                if Awake.shared.refused { Text("Location is off for wlcm, so iOS stops it when the phone is locked. Set it to “While Using the App” in Settings.").font(.footnote).foregroundStyle(Color.warm) }
            } else {
                Text("Off shift").font(.headline)
                Text("Alerts and the shift card come only while you are on shift. Locking the phone is fine; do not swipe wlcm away.").font(.footnote).foregroundStyle(Color.soft)
                HStack {
                    DatePicker("Until", selection: $end, displayedComponents: .hourAndMinute).fixedSize()
                    Spacer(minLength: 12)
                    Button("Start shift") {
                        var at = Calendar.current.dateComponents([.hour, .minute], from: end)
                        at.second = 0
                        let next = Calendar.current.nextDate(after: Date(), matching: at, matchingPolicy: .nextTime) ?? end
                        Task { await w.startShift(until: next) }
                    }
                    .buttonStyle(Key(fill: .mint2, ink: .black))
                }
            }
        }
        .confirmationDialog("End the shift? Alerts stop.", isPresented: $stopping, titleVisibility: .visible) { Button("End shift", role: .destructive) { Task { await w.endShift() } } }
    }
}

struct PcPanel: View {
    @EnvironmentObject private var w: Watcher
    var body: some View {
        Panel {
            Text("The PC is not connected").font(.headline).foregroundStyle(Color.warm)
            Text("It sleeps, or the CRM is closed. No new transfers come in.").font(.subheadline).foregroundStyle(Color.soft)
            Button("Wake PC") { Task { w.notice = await w.send("wake", "", "") ?? "Asked the PC to wake. It can take a minute." } }.buttonStyle(Key(fill: .mint2, ink: .black))
        }
    }
}

struct QuickbarView: View {
    let id: String
    @EnvironmentObject private var w: Watcher
    @Environment(\.dismiss) private var dismiss
    @State private var raises: [[String]] = []
    @State private var notes: [[String]] = []
    @State private var costs: [String: Double] = [:]
    @State private var cost: Double?
    @State private var raise = ""
    @State private var note = ""
    @State private var custom = ""
    @State private var reading: String? = "Reading the raises and notes from the PC…"
    @State private var ask: String?
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let row = w.row(id) {
                        RowView(row: row)
                        if let reading { Text(reading).font(.footnote).foregroundStyle(Color.soft) } else { choices }
                        if let error { Text(error).foregroundStyle(Color.warm) }
                        Group {
                            HStack { key("bc"); key("bcg") }
                            HStack { key("final"); key("apply") }
                            if !row.acOff { key("acoff") }
                        }
                        .disabled(busy).opacity(busy ? 0.5 : 1)
                        Text("Cancel, Hub, Companies and Suggested stay in the current app for this test version.").font(.footnote).foregroundStyle(Color.soft)
                    } else { Text("This transfer is no longer in the list.").foregroundStyle(Color.soft) }
                }
                .padding(14)
            }
            .background(Color.ground)
            .navigationTitle("Quickbar").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close") { dismiss() } }
        }
        .preferredColorScheme(.dark)
        .confirmationDialog(question, isPresented: Binding(get: { ask != nil }, set: { if !$0 { ask = nil } }), titleVisibility: .visible, presenting: ask) { action in
            Button("Yes, send") { send(action) }
        } message: { action in Text(([Act.what(action)] + (action == "acoff" ? [] : picked)).joined(separator: "\n")) }
        .task { await read() }
    }

    @ViewBuilder private var choices: some View {
        Panel {
            HStack { Text("Raise"); Spacer(); Picker("Raise", selection: $raise) { ForEach(raises, id: \.self) { Text($0[1]).tag($0[0]) } } }
            if let next = costs[raise], let cost, !raise.isEmpty { Text("Driver cost \(cost.formatted())€, then \(next.formatted())€").font(.footnote).foregroundStyle(Color.amber) }
            HStack { Text("Note"); Spacer(); Picker("Note", selection: $note) { ForEach(notes, id: \.self) { Text($0[1]).tag($0[0]) } } }
            if note == "__custom__" { TextField("Custom note…", text: $custom).padding(10).background(Color.raised, in: RoundedRectangle(cornerRadius: 10)) }
        }
    }

    private var question: String { ask.map { "\(Act.name($0)) for \(w.row(id)?.city ?? "")?" } ?? "" }

    private var picked: [String] {
        var out: [String] = []
        if !raise.isEmpty { out.append("Raise: " + (raises.first { $0[0] == raise }?[1] ?? raise)) }
        let words = note == "__custom__" ? custom : note
        if !words.isEmpty { out.append("Note: " + words) }
        return out
    }

    private func key(_ action: String) -> some View {
        Button(Act.name(action)) {
            error = nil
            if action != "acoff" && note == "__custom__" && custom.trimmingCharacters(in: .whitespaces).isEmpty { error = "Type the custom note first."; return }
            ask = action
        }
        .buttonStyle(action == "apply" ? Key() : Key.act(action))
    }

    private func send(_ action: String) {
        let city = w.row(id)?.city ?? "", bare = action == "acoff"
        busy = true
        Task {
            error = await w.send(action, id, city, raise: bare ? "" : raise, note: bare ? "" : note, custom: bare ? "" : custom)
            busy = false
            if error == nil { dismiss(); try? await Task.sleep(for: .seconds(0.6)); w.notice = "Sent to the PC: \(Act.name(action)) for \(city)" }
        }
    }

    /// The raise and note lists come from the PC with the transfer, as in the current app.
    private func read() async {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-quickbar") {
            raises = [["", "No raise"], ["10", "+10%"]]; notes = [["", "No note"]]; raise = "10"; cost = 44; costs = ["10": 48.4]; reading = nil
            return
        }
        #endif
        do {
            let asked = number(try await Relay.call("/api/command", ["type": "detail", "item": id])["now"]) ?? 0
            for _ in 0..<25 {
                try await Task.sleep(for: .seconds(1.2))
                guard let detail = try await Relay.call("/api/detail")["detail"] as? [String: Any], let card = detail["card"] as? [String: Any],
                      text(card["id"]) == id, (number(detail["at"]) ?? 0) >= asked else { continue }
                guard let quick = card["quick"] as? [String: Any] else { reading = "The PC has no Quickbar for this transfer: assigned, cancelled, or it left the list."; return }
                let pairs: (Any?) -> [[String]] = { ($0 as? [[Any]] ?? []).map { [text($0.first), $0.count > 1 ? text($0[1]) : ""] } }
                raises = pairs(quick["raise"]).filter { !["__amount__", "__to__"].contains($0[0]) }
                notes = pairs(quick["notes"])
                cost = number(quick["dc"])
                costs = (quick["pv"] as? [String: Any] ?? [:]).compactMapValues(number)
                raise = raises.first?[0] ?? ""
                note = notes.first?[0] ?? ""
                let suggested = text(quick["sr"])
                if number(quick["srOn"]) == 1, raises.contains(where: { $0[0] == suggested }) { raise = suggested }
                reading = nil
                return
            }
            reading = "The PC did not answer in 30 s. The buttons work without a raise or note."
        } catch is CancellationError {} catch { reading = "Could not read the raises: \(error.localizedDescription)" }
    }
}

struct TestView: View {
    @EnvironmentObject private var w: Watcher
    @Environment(\.dismiss) private var dismiss
    @State private var sound = Alerts.sound
    @State private var ring = Alerts.ring
    @State private var allowed = true
    @State private var leaving = false

    var body: some View {
        NavigationStack {
            List {
                Section("Alerts") {
                    Toggle("Sound on this device", isOn: $sound).onChange(of: sound) { _, now in Alerts.sound = now }
                    Toggle("Urgent ones ring like an alarm, also on silent", isOn: $ring).onChange(of: ring) { _, now in
                        guard now else { Alerts.ring = false; return }
                        Task { Alerts.ring = await Alerts.mayRing(); ring = Alerts.ring }
                    }
                    Text("Urgent: a new transfer with pickup in under 3 hours.").font(.footnote).foregroundStyle(Color.soft)
                    Button("Test: a new transfer, in 5 seconds") { Task { await Alerts.ask(); Alerts.test(urgent: false) } }
                    Button("Test: an urgent one, in 5 seconds") { Task { await Alerts.ask(); Alerts.test(urgent: true) } }
                    if !allowed { Text("Notifications are off for wlcm in Settings.").foregroundStyle(Color.warm) }
                }
                Section("This shift") {
                    ForEach(w.journal.summary, id: \.0) { LabeledContent($0.0, value: $0.1) }
                    ShareLink("Share the test log", item: w.journal.report)
                }
                Section("What happened") { ForEach(w.journal.lines.suffix(60).reversed()) { line in LabeledContent(line.text, value: line.at.formatted(date: .omitted, time: .shortened)) } }
                Section {
                    if let end = Alerts.signedUntil { LabeledContent("Load it again before", value: end.formatted(.dateTime.weekday(.wide).day().month().hour().minute())) }
                    LabeledContent("Version", value: "0.1 (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"))")
                    Button("Unpair this device", role: .destructive) { leaving = true }
                }
            }
            .navigationTitle("Test").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close") { dismiss() } }
        }
        .preferredColorScheme(.dark)
        .confirmationDialog("Unpair this device?", isPresented: $leaving, titleVisibility: .visible) { Button("Unpair", role: .destructive) { Task { await w.endShift(); w.unpair(); dismiss() } } }
        .task { allowed = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus != .denied }
    }
}

#if DEBUG
struct CardsPicture: View {
    private var all: [ShiftAttributes.ContentState] {
        [.init(mode: .need, item: "1", kind: "New on Today", city: "Rome", word: "A/C", deadline: Date().addingTimeInterval(720), line: "15:30 · Airbnb · Sedan · 60€ · 44€", action: "bcg", more: 2),
         .init(mode: .sure, item: "1", city: "Santa Cruz de Tenerife", line: Act.what("bcg"), action: "bcg"),
         .init(mode: .failed, item: "1", city: "Rome", line: "No connection to the box", action: "bcg"),
         .init(mode: .auto, city: "Final BC for Rome", line: "Next: A/C off for Paris", action: "stop", until: Date().addingTimeInterval(1500)),
         .init(mode: .away, line: "It sleeps, or the CRM is closed.", action: "wake")]
    }
    var body: some View {
        VStack(spacing: 8) { ForEach(all, id: \.self) { ShiftCard(s: $0).background(Color.panel, in: RoundedRectangle(cornerRadius: 22)) } }
            .padding(10).frame(maxWidth: 420).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(hex: 0x3A4A5A))
    }
}
#endif
