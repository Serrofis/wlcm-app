import SwiftUI
import UniformTypeIdentifiers
import UserNotifications
import WidgetKit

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
        if args.contains("-widgets") { WidgetsPicture() } else if args.contains("-cards") { CardsPicture() } else if args.contains("-pair") { PairView() } else {
            page.onAppear {
                let demo = ["-demo", "-quickbar", "-auto", "-transfer", "-watch", "-table", "-rows", "-find", "-remove", "-work", "-shift", "-hub", "-settings", "-people", "-out", "-overview", "-world", "-worlddots", "-worldplain", "-worldcity"]
                if args.contains(where: demo.contains) { w.demo() }
                if args.contains("-quickbar") || args.contains("-hub") || args.contains("-remove") || args.contains("-people") { w.target = "106" }
                if args.contains("-transfer") { w.open = "106" }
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

func left(_ end: Date) -> String {
    let minutes = max(0, Int(end.timeIntervalSinceNow / 60))
    return minutes < 60 ? "\(minutes) min" : String(format: "%d:%02d", minutes / 60, minutes % 60)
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
            StatusLine()
            if let until = w.shiftEnd {
                HStack {
                    Text("On shift until \(clock(until))").font(.system(size: 15, weight: .bold)).foregroundStyle(Color.mint2)
                    Spacer()
                    Button("End") { stopping = true }.font(.system(size: 14, weight: .bold)).buttonStyle(.plain)
                        .padding(.horizontal, 16).frame(height: 36).background(Color.edge, in: Capsule())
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
    @State private var costs: [String: Double] = [:] // the driver cost after each raise
    @State private var level: Double? // how far it is raised already, in %
    @State private var cost: Double?
    @State private var raise = ""
    @State private var note = ""
    @State private var custom = ""
    @State private var last = "" // the last task note, for "Remove the last note"
    private static let remove = "__removelast__"
    private var removing: Bool { note == Self.remove }
    @State private var amount = ""
    @State private var reading: String? = "Reading the raises and notes from the PC…"
    @State private var ask: String?
    @State private var error: String?
    @State private var busy = false
    @State private var hub = ProcessInfo.processInfo.arguments.contains("-hub")
    @State private var messages: [String] = []
    @State private var details = ""
    @State private var picking: Bool? = ProcessInfo.processInfo.arguments.contains("-people") ? false : nil // Suggested, or true: Companies

    var body: some View {
        NavigationStack {
            // swapped, not pushed: a push from here never came up in the simulator
            if let companies = picking {
                PeopleView(id: id, companies: companies, back: { picking = nil }) { if w.wide != true { w.open = nil }; dismiss() }
            } else { buttons }
        }
        .preferredColorScheme(.dark)
        .confirmationDialog(question, isPresented: Binding(get: { ask != nil }, set: { if !$0 { ask = nil } }), titleVisibility: .visible, presenting: ask) { action in
            if removing && !bare(action) { Button(raise.isEmpty ? "Yes, remove the note" : "Yes, remove the note and raise", role: .destructive) { send(action) } } else { Button("Yes, send") { send(action) } }
        } message: { action in Text(((removing && action == "apply" ? [] : [Act.what(action)]) + (bare(action) ? [] : picked)).joined(separator: "\n")) }
        .task { await read() }
        .onChange(of: note) { if removing { raise = "" } } // no raise by surprise with it; here, because the list is not always on screen
    }

    private var buttons: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let row = w.row(id) {
                    RowView(row: row)
                    if let reading { Text(reading).font(.footnote).foregroundStyle(Color.soft) } else { choices }
                    if let error { Text(error).foregroundStyle(Color.warm) }
                    Picker("", selection: $hub) { Text("CRM").tag(false); Text("Hub").tag(true) }.pickerStyle(.segmented)
                    if hub { HubSteps(row: row) { problem in if let problem { error = problem } else { left("Hub steps", row.city) } } } else { Group {
                        HStack { key("bc"); key("bcg") }
                        HStack { key("final"); key("apply") }
                        HStack {
                            key(row.acOff ? "ac" : "acoff")
                            if !messages.isEmpty {
                                Menu("Copy message") {
                                    Button("Details only, no message") { copy("", row) }
                                    ForEach(messages, id: \.self) { one in Button(one.count > 60 ? one.prefix(59) + "…" : one) { copy(one, row) } }
                                }
                                .menuStyle(.button).buttonStyle(Key())
                            }
                        }
                    }
                    .disabled(busy).opacity(busy ? 0.5 : 1)
                    HStack {
                        Button("Suggested") { picking = false }.buttonStyle(Key(fill: Color(hex: 0xB79CFF), ink: .black))
                        Button("Companies") { picking = true }.buttonStyle(Key(fill: Color(hex: 0xF2C14E), ink: .black))
                    } }
                    Text("Cancel is on the transfer’s page.").font(.footnote).foregroundStyle(Color.soft)
                } else { Text("This transfer is no longer in the list.").foregroundStyle(Color.soft) }
            }
            .padding(14)
        }
        .background(Color.ground)
        .navigationTitle("Quickbar").navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Close") { dismiss() } }
    }

    @ViewBuilder private var choices: some View {
        Panel {
            HStack { Text("Raise"); Spacer(); Picker("Raise", selection: $raise) { ForEach(raises, id: \.self) { Text($0[1]).tag($0[0]) } } }
            if let line = costLine { Text(line).font(.footnote).foregroundStyle(Color.amber) }
            if raise == "__amount__" || raise == "__to__" {
                TextField(raise == "__to__" ? "% of the original driver cost (0 = original)" : "New driver cost €", text: $amount)
                    .keyboardType(.decimalPad).padding(10).background(Color.raised, in: RoundedRectangle(cornerRadius: 10))
            }
            HStack { Text("Note"); Spacer(); Picker("Note", selection: $note) { ForEach(notes, id: \.self) { Text($0[1]).tag($0[0]) } } }
            if removing { Text("Last note: “\(last)”. Press Apply to remove it.").font(.footnote).foregroundStyle(Color.amber) }
            if note == "__custom__" { TextField("Custom note…", text: $custom).padding(10).background(Color.raised, in: RoundedRectangle(cornerRadius: 10)) }
        }
    }

    private var costLine: String? {
        guard !raise.isEmpty, let next = costs[raise], let cost else { return nil }
        if next <= cost { return "Already at \(level.map { "+\($0.formatted(.number.precision(.fractionLength(0...1))))%" } ?? "that raise"), stays at \(cost.formatted())€" }
        return "Driver cost \(cost.formatted())€, then \(next.formatted())€"
    }

    private var question: String { ask.map { "\(removing && $0 == "apply" ? "Remove the last note" : Act.name($0)) for \(w.row(id)?.city ?? "")?" } ?? "" }

    private var picked: [String] {
        var out: [String] = []
        if !raise.isEmpty { out.append(raise == "__amount__" ? "Raise: driver cost to \(amount)€" : raise == "__to__" ? "Raise: set to +\(amount)% of the original driver cost (can lower)" : "Raise: " + (raises.first { $0[0] == raise }?[1] ?? raise)); if let costLine { out.append(costLine) } }
        let words = note == "__custom__" ? custom : note
        if removing { out.insert("Removes the last note for good, whoever wrote it: “\(last)”", at: 0) } else if !words.isEmpty { out.append("Note: " + words) }
        return out
    }

    private func key(_ action: String) -> some View {
        Button(Act.name(action)) {
            error = nil
            if !bare(action) && note == "__custom__" && custom.trimmingCharacters(in: .whitespaces).isEmpty { error = "Type the custom note first."; return }
            if !bare(action) && removing && action != "apply" { error = "Removing the note works with Apply only."; return }
            if !bare(action) && raiseValue == nil { error = raise == "__to__" ? "Type the % to set first (0-100)." : "Type the new driver cost first."; return }
            ask = action
        }
        .buttonStyle(action == "apply" || action == "ac" ? Key() : Key.act(action))
    }

    private func bare(_ action: String) -> Bool { action == "acoff" || action == "ac" }
    private func copy(_ message: String, _ row: Row) {
        UIPasteboard.general.string = (message.isEmpty ? "" : message + "\n\n") + details
        dismiss()
        Task { try? await Task.sleep(for: .seconds(0.6)); w.notice = "Copied for \(row.city)" }
    }
    /// Sent: back to the list, with one line that says so
    private func left(_ what: String, _ city: String) {
        if w.wide != true { w.open = nil }
        dismiss()
        Task { try? await Task.sleep(for: .seconds(0.6)); w.notice = "Sent to the PC: \(what) for \(city)" }
    }

    private func send(_ action: String) {
        let city = w.row(id)?.city ?? "", bare = bare(action)
        busy = true
        Task {
            error = await w.send(action, id, city, raise: bare ? "" : raiseValue ?? "", note: bare ? "" : note, custom: bare ? "" : removing ? last : custom)
            busy = false
            if error == nil { left(removing && !bare ? "remove the last note" : Act.name(action), city) }
        }
    }

    /// The raise and note lists come from the PC with the transfer, as in the current app.
    private func read() async {
        do {
            let card = try await w.read(id)
            guard let quick = card["quick"] as? [String: Any] else { reading = "The PC has no Quickbar for this transfer: assigned, cancelled, or it left the list."; return }
            let pairs: (Any?) -> [[String]] = { ($0 as? [[Any]] ?? []).map { [text($0.first), $0.count > 1 ? text($0[1]) : ""] } }
            raises = pairs(quick["raise"])
            last = text(quick["ln"])
            notes = pairs(quick["notes"]).filter { $0[0] != Self.remove || !last.isEmpty } // the PC checks this text again before it removes the note
            cost = number(quick["dc"])
            details = text(quick["det"])
            messages = details.isEmpty ? [] : (quick["msgs"] as? [Any] ?? []).map { text($0) }.filter { !$0.isEmpty }
            costs = (quick["pv"] as? [String: Any] ?? [:]).compactMapValues(number)
            level = number(quick["lv"])
            raise = raises.first?[0] ?? ""
            note = notes.first?[0] ?? ""
            let suggested = text(quick["sr"])
            if number(quick["srOn"]) == 1, raises.contains(where: { $0[0] == suggested }) { raise = suggested }
            reading = nil
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-remove") { note = Self.remove; try? await Task.sleep(for: .seconds(2)); ask = "apply" }
            #endif
        } catch is CancellationError {} catch { reading = "Could not read the raises: \(error.localizedDescription) The buttons work without a raise or note." }
    }

    private var typedAmount: Double? { Double(amount.replacingOccurrences(of: ",", with: ".")) }
    /// What the PC gets for the raise; nil: something still has to be typed
    private var raiseValue: String? {
        if raise == "__amount__" { return typedAmount.flatMap { $0 > 0 ? "eur:" + plain($0) : nil } }
        if raise == "__to__" { return typedAmount.flatMap { (0...100).contains($0) ? "to:" + plain($0) : nil } }
        return raise
    }
    private func plain(_ value: Double) -> String { value == value.rounded() ? String(Int(value)) : String((value * 100).rounded() / 100) }
}

struct TestView: View {
    @EnvironmentObject private var w: Watcher
    @Environment(\.dismiss) private var dismiss
    @State private var sound = Alerts.sound
    @State private var ring = Alerts.ring
    @State private var allowed = true
    @State private var leaving = false
    @State private var copied = false

    var body: some View {
        NavigationStack {
            List {
                SettingsList()
                Section("Alerts on this device") {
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
                Section("Widgets") {
                    Button("Copy the widget key") {
                        guard let key = Keychain.token else { return }
                        // only on this device, and gone after 5 minutes
                        UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: key]], options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(300)])
                        copied = true
                    }
                    Text(copied ? "Copied for 5 minutes. Hold the widget, press Edit Widget, and paste it." : "Add the wlcm widget to your Home Screen first. It needs this key once, to read the numbers by itself.").font(.footnote).foregroundStyle(copied ? Color.mint2 : .soft)
                }
                Section("This shift") {
                    ForEach(w.journal.summary, id: \.0) { LabeledContent($0.0, value: $0.1) }
                    ShareLink("Share the test log", item: w.journal.report)
                }
                Section("What happened") { ForEach(w.journal.lines.suffix(60).reversed()) { line in LabeledContent(line.text, value: line.at.formatted(date: .omitted, time: .shortened)) } }
                Section {
                    if let end = Alerts.signedUntil { LabeledContent("Load it again before", value: end.formatted(.dateTime.weekday(.wide).day().month().hour().minute())) }
                    LabeledContent("Version", value: "\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"))")
                    Button("Unpair this device", role: .destructive) { leaving = true }
                }
            }
            .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close") { dismiss() } }
        }
        .preferredColorScheme(.dark)
        .confirmationDialog("Unpair this device?", isPresented: $leaving, titleVisibility: .visible) { Button("Unpair", role: .destructive) { Task { await w.endShift(); w.unpair(); dismiss() } } }
        .task { allowed = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus != .denied }
    }
}

#if DEBUG
struct WidgetsPicture: View {
    private let auto = HomeEntry(items: [.init(id: "3", city: "Lisbon", what: "BC & Group")], open: 14, untagged: 5, all: 164, covered: 150, automation: true)
    private func one(_ e: HomeEntry, _ family: WidgetFamily, _ width: CGFloat, _ height: CGFloat) -> some View {
        HomeFace(e: e, family: family).padding(family == .accessoryRectangular || family == .accessoryCircular ? 8 : 16).frame(width: width, height: height)
            .background(Color.panel, in: RoundedRectangle(cornerRadius: family == .accessoryCircular ? 38 : 22))
    }
    var body: some View {
        VStack(spacing: 14) {
            one(.sample, .systemMedium, 364, 170)
            HStack(spacing: 24) { one(.sample, .systemSmall, 170, 170); one(HomeEntry(open: 8), .systemSmall, 170, 170) }
            one(auto, .systemMedium, 364, 170)
            HStack(spacing: 24) { one(HomeEntry(state: .setup), .systemSmall, 170, 170); one(.sample, .accessoryRectangular, 172, 76) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(hex: 0x3A4A5A))
    }
}
struct CardsPicture: View {
    private var all: [ShiftAttributes.ContentState] {
        [.init(mode: .need, item: "1", kind: "New on Today", city: "Rome", word: "A/C", deadline: Date().addingTimeInterval(720), line: "15:30 · Airbnb · Sedan · 60€ · 44€", action: "bcg", more: 2),
         .init(mode: .sure, item: "1", city: "Santa Cruz de Tenerife", line: Act.what("bcg"), action: "bcg"),
         .init(mode: .failed, item: "1", city: "Rome", line: "No connection to the box", action: "bcg"),
         .init(mode: .auto, city: "14 unassigned, 5 untagged", line: "164 in all · 153 covered · 3 lost", action: "stop", until: Date().addingTimeInterval(1500)),
         .init(mode: .need, item: "1", kind: "Needs you: BC & Group", city: "Lisbon", line: "The group message was not sent", left: "bcg", again: true),
         .init(mode: .away, line: "It sleeps, or the CRM is closed.", action: "wake")]
    }
    var body: some View {
        VStack(spacing: 8) { ForEach(all, id: \.self) { ShiftCard(s: $0).background(Color.panel, in: RoundedRectangle(cornerRadius: 22)) } }
            .padding(10).frame(maxWidth: 420).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(hex: 0x3A4A5A))
    }
}
#endif
