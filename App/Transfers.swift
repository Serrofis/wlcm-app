// The main screens, laid out as in the current app: Transfers (iPhone: one column; iPad: list left, transfer right), History, Watch.
import SwiftUI

enum Day: String, CaseIterable {
    case today = "Today", tomorrow = "Tomorrow", later = "2-4 days"
    var key: String { self == .today ? "today" : self == .tomorrow ? "tomorrow" : "later" }
    func has(_ row: Row) -> Bool { self == .later ? row.day != "today" && row.day != "tomorrow" : row.day == key }
}

struct MainView: View {
    @EnvironmentObject private var w: Watcher
    @State private var tab = ProcessInfo.processInfo.arguments.contains("-watch") ? 2 : ProcessInfo.processInfo.arguments.contains("-find") ? 1 : ProcessInfo.processInfo.arguments.contains { $0 == "-overview" || $0.hasPrefix("-world") } ? 3 : 0
    @State private var testing = ProcessInfo.processInfo.arguments.contains("-settings")

    /// One sheet at a time: the Quickbar goes over the transfer it came from, and back to it
    enum Page: Identifiable {
        case quickbar(String), transfer(String), test, outs
        var id: String { switch self { case .quickbar(let id): "q" + id; case .transfer(let id): "t" + id; case .test: "test"; case .outs: "outs" } }
    }
    private var sheet: Page? {
        if let id = w.target { return .quickbar(id) }
        if let id = w.open, w.wide == false { return .transfer(id) }
        if w.sending { return .outs }
        return testing ? .test : nil
    }
    private func close() { if w.target != nil { w.target = nil } else if w.open != nil, w.wide == false { w.open = nil } else if w.sending { w.sending = false } else { testing = false } }
    private var watching: Int { w.pc.acOff.count + w.pc.reminders.count }

    var body: some View {
        GeometryReader { geo in
            TabView(selection: $tab) {
                Tab("Transfers", systemImage: "list.bullet", value: 0) { frame { TransfersView(wide: geo.size.width >= 900 && !ProcessInfo.processInfo.arguments.contains("-table"), width: geo.size.width) } }
                Tab("Overview", systemImage: "square.grid.2x2", value: 3) { frame { OverviewView(tab: $tab) } }
                Tab("History", systemImage: "clock.arrow.circlepath", value: 1) { frame { HistoryView(tab: $tab) } }
                Tab("Watch", systemImage: "eye", value: 2) { frame { WatchView(tab: $tab) } }.badge(watching)
            }
            .onChange(of: geo.size.width, initial: true) { _, now in w.wide = now >= 900 }
        }
        .onChange(of: w.target) { _, now in if now != nil { testing = false } }
        .sheet(item: Binding(get: { sheet }, set: { if $0 == nil { close() } })) { page in
            switch page {
            case .quickbar(let id): QuickbarView(id: id)
            case .transfer(let id): NavigationStack { TransferPage(id: id).navigationBarTitleDisplayMode(.inline) }.preferredColorScheme(.dark)
            case .test: TestView()
            case .outs: OutView()
            }
        }
        .alert(w.notice ?? "", isPresented: Binding(get: { w.notice != nil && sheet == nil }, set: { if !$0 { w.notice = nil } })) { Button("OK") {} }
    }

    private func frame(@ViewBuilder _ content: () -> some View) -> some View {
        NavigationStack {
            content().background(Color.ground).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        HStack(spacing: 8) {
                            Circle().fill(!w.pcOn ? Color.warm : w.pc.mode == "on" || !w.autos.values.allSatisfy { !$0.on } ? Color(hex: 0x3DDC84) : Color(hex: 0xFFA51F)).frame(width: 10, height: 10)
                            Text("wlcm").font(.system(size: 20, weight: .bold))
                        }
                        .fixedSize()
                    }
                    .sharedBackgroundVisibility(.hidden)
                    ToolbarItem(placement: .topBarTrailing) { Seen().fixedSize() }.sharedBackgroundVisibility(.hidden)
                    ToolbarItem(placement: .topBarTrailing) { Button("Settings and test", systemImage: "gearshape") { testing = true } }
                }
        }
    }
}

/// "PC 2 s ago"
private struct Seen: View {
    @EnvironmentObject private var w: Watcher
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { time in
            Text(line(time.date)).font(.system(size: 13).monospacedDigit()).foregroundStyle(w.pcOn ? Color.soft : .warm)
        }
    }
    private func line(_ now: Date) -> String {
        guard let seen = w.pc.seen else { return w.lastCheck == nil ? "" : "PC never seen" }
        let ago = max(0, Int(now.timeIntervalSince(seen))), said = ago < 60 ? "\(ago) s ago" : ago < 3600 ? "\(ago / 60) min ago" : "\(ago / 3600) h ago"
        return w.pcOn ? "PC " + said : "PC away, " + said
    }
}

// MARK: Transfers

struct TransfersView: View {
    let wide: Bool
    let width: CGFloat
    @EnvironmentObject private var w: Watcher
    @State private var day = Day.today
    @State private var find = ""
    @State private var all = false
    @State private var switching = false
    @State private var sure: Need?
    @State private var left: Auto.Left?
    @State private var back: Row?

    private var listWidth: CGFloat { wide ? min(760, width * 0.54) : width }
    private var rows: [Row] {
        let word = find.lowercased().trimmingCharacters(in: .whitespaces)
        return w.rows.filter { row in
            guard day.has(row) else { return false }
            guard !word.isEmpty else { return true }
            let ac = row.acOff ? ((row.acBack ?? .distantPast) > Date() ? "a/c timer ac timer" : "a/c off ac off") : ""
            return ([row.city, row.label, row.partner, row.car, ac] + row.chips.map(\.text) + row.raises.map(\.text)).joined(separator: " ").lowercased().contains(word)
        }
    }

    var body: some View {
        HStack(spacing: 14) {
            ScrollView {
                VStack(spacing: 10) {
                    ShiftPanel()
                    if let text = w.problem { Text(text).foregroundStyle(Color.warm).frame(maxWidth: .infinity, alignment: .leading) }
                    if !w.pcOn { PcPanel() }
                    if let hub = w.pc.hub, w.hubDone != hub.id { HubWarningBox(one: hub).transition(.move(edge: .top).combined(with: .opacity)) }
                    OutBar { w.sending = true }
                    if w.preparing != nil, w.outs.isEmpty { HStack(spacing: 10) { ProgressView(); Text("The PC prepares it. It opens here in a moment.").font(.footnote).foregroundStyle(Color.soft); Spacer() } }
                    days
                    counts
                    needBox
                    if w.pcOn { AutomationBar(day: day) }
                    if !wide { ActivityPanel(all: $all, short: true) }
                    TextField("Search city, order, partner, tag", text: $find).autocorrectionDisabled().textInputAutocapitalization(.never)
                        .padding(12).background(Color.panel, in: RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.edge))
                    list
                }
                .padding(.horizontal, wide ? 0 : 12).padding(.vertical, 10)
            }
            .defaultScrollAnchor(ProcessInfo.processInfo.arguments.contains("-rows") ? .bottom : .top) // -rows: for the test pictures
            .scrollDismissesKeyboard(.interactively)
            .frame(width: wide ? listWidth : nil)
            if wide { pane.frame(maxWidth: .infinity, maxHeight: .infinity).padding(.vertical, 10) }
        }
        .padding(.horizontal, wide ? 18 : 0)
        .confirmationDialog("Show 2-4 days?", isPresented: $switching, titleVisibility: .visible) {
            Button("Show 2-4 days") { day = .later; Task { await w.page(later: true) } }
        } message: { Text("The CRM tab on the PC goes to the 2-4 days page. Today and Tomorrow stop updating until you switch back, so no new transfer alerts come meanwhile.") }
        .confirmationDialog(question, isPresented: Binding(get: { sure != nil }, set: { if !$0 { sure = nil } }), titleVisibility: .visible, presenting: sure) { need in
            Button("Yes, send") { send(need.action, need.row.id, need.row.city) }
        } message: { need in Text(Act.what(need.action)) }
    }

    private var question: String { sure.map { "\(Act.name($0.action)) for \($0.row.city)?" } ?? "" }
    private func send(_ action: String, _ id: String, _ city: String) {
        Task { w.notice = await w.send(action, id, city) ?? "Sent to the PC: \(Act.name(action)) for \(city)" }
    }

    private var days: some View {
        HStack(spacing: 4) {
            ForEach(Day.allCases, id: \.self) { one in
                Button { pick(one) } label: {
                    Text(one.rawValue).font(.system(size: 15, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 40)
                        .background(day == one ? Color.raised : .clear, in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(day == one ? Color.edge : .clear))
                        .foregroundStyle(day == one ? Color.white : .soft).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4).background(Color.panel, in: RoundedRectangle(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.edge))
    }
    private func pick(_ one: Day) {
        guard one != day else { return }
        if one == .later, !w.pc.later { switching = true; return }
        day = one
        Task { await w.page(later: one == .later) }
    }

    private var counts: some View {
        let mine = w.rows.filter(day.has)
        let chips = Group {
            count(mine.count, "unassigned", .white)
            count(mine.filter(\.noTag).count, "untagged", .white)
            if day == .today, let v = w.volume {
                count(v.all, "volume", .white)
                count(v.covered, "covered", Color(hex: 0x6FD16F))
                count(v.lost, "lost", Color(hex: 0xFF8A80))
                count(v.pending, "pending", Color(hex: 0xFFC94D))
            }
        }
        return ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 6) { chips } }
    }
    private func count(_ n: Int, _ name: String, _ color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text("\(n)").font(.system(size: 17, weight: .bold).monospacedDigit()).foregroundStyle(color)
            Text(name).font(.system(size: 11.5)).foregroundStyle(Color.soft)
        }
        .padding(.horizontal, 10).frame(height: 34).background(Color.panel, in: RoundedRectangle(cornerRadius: 11)).overlay(RoundedRectangle(cornerRadius: 11).stroke(Color.edge))
    }

    /// While Today's automation runs: only what it left for you. Otherwise every transfer that waits for a step.
    @ViewBuilder private var needBox: some View {
        let autos = w.left
        if !autos.isEmpty {
            if !w.needs.isEmpty { waiting(w.needs, also: autos.count) }
            Panel {
                if w.needs.isEmpty { needTitle(autos.count) } // one title for both boxes
                ForEach(autos, id: \.key) { one in
                    VStack(alignment: .leading, spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(one.day == "tomorrow" ? "Tomorrow " : "")\(one.city): \(one.what)").font(.system(size: 16, weight: .bold)).lineLimit(1).minimumScaleFactor(0.8)
                            Text(one.why).font(.system(size: 13)).foregroundStyle(Color.soft)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()).onTapGesture { w.open = one.id }
                        HStack(spacing: 8) {
                            if one.again { Button("Try again") { left = one }.buttonStyle(Key(fill: .mint2, ink: .black)) }
                            Button("I did it") { send("did:" + one.kind, one.id, one.city) }.buttonStyle(Key())
                        }
                    }
                }
            }
            .confirmationDialog(left.map { "Try \($0.what) for \($0.city) again?" } ?? "", isPresented: Binding(get: { left != nil }, set: { if !$0 { left = nil } }), titleVisibility: .visible, presenting: left) { one in
                Button("Yes, try again") { send("retry:" + one.kind, one.id, one.city) }
            }
        } else if !w.needs.isEmpty { waiting(w.needs) }
    }
    private func needTitle(_ count: Int) -> some View {
        Text(count == 1 ? "1 needs you" : "\(count) need you").font(.headline).foregroundStyle(Color.mint2)
    }
    private func waiting(_ needs: [Need], also: Int = 0) -> some View {
            Panel {
                needTitle(needs.count + also)
                ForEach(needs.prefix(3)) { need in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(need.row.city).font(.system(size: 16, weight: .bold)).lineLimit(1)
                            HStack(spacing: 4) {
                                Text(need.kind + ",").foregroundStyle(Color.soft)
                                Text(need.word).foregroundStyle(Color.amber)
                                if let end = need.deadline { Text(pastLeft(end)).foregroundStyle(Color.amber) }
                            }
                            .font(.system(size: 13)).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        .onTapGesture { w.open = need.row.id }
                        Button(Act.name(need.action)) { sure = need }.buttonStyle(Key.act(need.action)).frame(width: 124)
                    }
                }
                if needs.count > 3 { Text("and \(needs.count - 3) more in the list").font(.footnote).foregroundStyle(Color.soft) }
            }
    }

    @ViewBuilder private var list: some View {
        let table = listWidth >= 600, shown = rows
        let moving = w.pcOn && !w.pc.page.isEmpty && w.pc.later != (day == .later)
        if let at = w.listAt, Date().timeIntervalSince(at) > 600 { note("This list is from \(Int(Date().timeIntervalSince(at) / 60)) min ago. Is the PC still connected?", .amber) }
        if moving {
            note("Switching the PC to the \(day == .later ? "2-4 days" : "Today-Tomorrow") page. The list comes in a few seconds.", .amber)
        } else if shown.isEmpty {
            note(w.lastCheck == nil ? "Reading the list…" : find.isEmpty ? "No transfers on \(day.rawValue)." : "Nothing matches “\(find)”.", .soft)
        } else {
            LazyVStack(spacing: 6) {
                if table { TableHead() }
                ForEach(shown) { row in
                    RowView(row: row, table: table, roomy: listWidth >= 500, chosen: wide && w.open == row.id, job: w.plan?.job(row.id), back: { back = row })
                        .onTapGesture { w.open = row.id }
                        .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .scale(scale: 0.96).combined(with: .opacity)))
                }
            }
            .animation(.snappy(duration: 0.4), value: shown.map(\.id))
            .confirmationDialog(back.map { "A/C back on for \($0.city)?" } ?? "", isPresented: Binding(get: { back != nil }, set: { if !$0 { back = nil } }), titleVisibility: .visible, presenting: back) { row in
                Button("Yes, A/C back on") { send("acon", row.id, row.city) }
            }
        }
        Text([w.pc.waitLine, w.pc.version.isEmpty ? "" : "PC v" + w.pc.version].filter { !$0.isEmpty }.joined(separator: " · ")).font(.footnote).foregroundStyle(Color(hex: 0x71717A)).frame(maxWidth: .infinity, alignment: .leading)
    }
    private func note(_ text: String, _ color: Color) -> some View { Text(text).foregroundStyle(color).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6) }

    /// iPad, right side: the transfer, or the activity while none is open
    @ViewBuilder private var pane: some View {
        if let id = w.open {
            TransferPage(id: id).id(id).background(Color.panel, in: RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.edge))
        } else {
            ScrollView { ActivityPanel(all: .constant(true), short: false) }
        }
    }
}

/// "PC · WA · refresh 0:11"
struct StatusLine: View {
    @EnvironmentObject private var w: Watcher
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { time in
            HStack(spacing: 5) {
                Text(w.pcOn ? "PC" : "PC not connected").foregroundStyle(w.pcOn ? Color.mint2 : .warm)
                if w.pcOn, let wa = w.pc.whatsapp { dot; Text(wa ? "WA" : "WhatsApp not connected").foregroundStyle(wa ? Color.mint2 : .warm) }
                if w.pcOn, let on = w.pc.refreshOn { dot; Text("refresh " + refresh(on, time.date)).foregroundStyle(on ? Color.soft : .warm).monospacedDigit() }
                Spacer(minLength: 0)
            }
            .font(.system(size: 12.5)).lineLimit(1)
        }
    }
    private var dot: some View { Text("·").foregroundStyle(Color.soft) }
    private func refresh(_ on: Bool, _ now: Date) -> String {
        guard on else { return "off" }
        guard let next = w.pc.refresh else { return "held" }
        return next > now ? countdown(next, now: now) : "now"
    }
}

// MARK: the automations

struct AutomationBar: View {
    let day: Day
    @EnvironmentObject private var w: Watcher
    @State private var asking: String? // start, stop, run
    @State private var sent: Date?
    @State private var leaving: Plan.Mine? // your own action to skip: it has no Undo, so it asks

    private var auto: Auto? { w.autos[day.key] }
    /// The other day's automation, when it runs: it can be stopped from here too
    private var other: String? { (day == .today ? ["tomorrow"] : day == .tomorrow ? ["today"] : ["today", "tomorrow"]).first { w.autos[$0]?.on == true } }
    private var waits: Bool { sent.map { Date().timeIntervalSince($0) < 8 } ?? false }

    var body: some View {
        let runs = day == .later || (day == .today && auto?.on != true) || auto == nil
        let busy = w.pc.run?.day == day.key || w.pc.lock?.day == day.key
        VStack(alignment: .leading, spacing: 6) {
            if let auto {
                if auto.on { running(auto) } else {
                    HStack(spacing: 8) {
                        big("Start " + Auto.name(day.key), "play.fill", .mint2) { asking = "start" }.disabled(!auto.here || auto.old || waits).opacity(!auto.here || auto.old || waits ? 0.5 : 1)
                        if runs, !busy { run.frame(width: 124) }
                    }
                    let line = !auto.here ? "The PC shows another page. Open Today-Tomorrow there to start it." : auto.old ? "Load the newest wlcm on the PC first: this version does not stop after 30 minutes." : auto.line
                    if !line.isEmpty { Text(line).font(.footnote).foregroundStyle(auto.bad ? Color.warm : .soft) }
                }
            }
            if runs, busy || auto == nil { run }
            if let other {
                HStack(spacing: 8) {
                    Text("\(Auto.name(other)) is running" + (w.autos[other]?.until.map { ", until " + clock($0) } ?? "")).font(.footnote).foregroundStyle(Color.soft)
                    Spacer(minLength: 4)
                    Button(other == "today" ? "Stop Today" : "Stop Tomorrow") { asking = "stop:" + other }.font(.system(size: 13, weight: .bold)).foregroundStyle(Color.mint2).buttonStyle(.plain)
                        .padding(.horizontal, 12).frame(height: 32).background(Color.mint2.opacity(0.1), in: Capsule()).overlay(Capsule().stroke(Color.mint2.opacity(0.4))).disabled(waits)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .confirmationDialog(title, isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), titleVisibility: .visible, presenting: asking) { what in
            if what == "run" {
                Button("Start once") { go("start", run: true) }
                Button("Lock, every 5 min") { go("lock", run: true) }
            } else if what.hasPrefix("stop:") { Button("Yes, stop") { sent = Date(); Task { await w.automation(String(what.dropFirst(5)), "stop") } } } else if what == "endrun" { Button("Yes, stop") { go("stop", run: true) } } else { Button(what == "stop" ? "Yes, stop" : "Start") { go(what) } }
        } message: { what in
            Text(what == "start" ? auto?.what(day.key) ?? "" : what == "run" ? "It works on every city" + (day == .later ? ", BC without the group." : ".") : "It stops after the step it is doing.")
        }
        .background { // a second question needs a view of its own
            Color.clear.confirmationDialog(leaving.map { "Skip your \($0.text)?" } ?? "", isPresented: Binding(get: { leaving != nil }, set: { if !$0 { leaving = nil } }), titleVisibility: .visible, presenting: leaving) { one in
                Button("Yes, skip it") { w.skip(["mine": one.skip], one.text) }
            } message: { _ in Text("Its group message is not sent if it has not gone out yet. A broadcast that already started is finished. This has no undo.") }
        }
    }

    private var title: String {
        switch asking {
        case "start": return "Start \(Auto.name(day.key)) now?"
        case "stop": return "Stop \(Auto.name(day.key))?"
        case "stop:today": return "Stop Today’s automation?"
        case "stop:tomorrow": return "Stop Tomorrow’s automation?"
        case "run": return "Start the \(day.rawValue) run now?"
        default: return "Stop the \(day.rawValue) run?"
        }
    }
    private func go(_ value: String, run: Bool = false) {
        sent = Date()
        Task { await w.automation(day.key, value, run: run) }
    }

    /// The circle, what it does now and what comes next with the times
    private func running(_ auto: Auto) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { time in
            let plan = w.plan ?? Plan([:], skew: 0), dial = plan.dial(time.date, wait: auto.wait)
            let next = plan.steps.filter { ($0.at ?? .distantFuture) > time.date }
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 12) {
                    Ring(plan: plan, wait: auto.wait, size: w.wide == true ? 66 : 54)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(dial.small).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(dial.bad ? Color.warm : .soft)
                        Text(dial.title).font(.system(size: w.wide == true ? 19 : 16, weight: .bold)).lineLimit(2).minimumScaleFactor(0.8).id(dial.title).transition(.push(from: .bottom))
                        if !dial.line.isEmpty { Text(dial.line).font(.system(size: 12.5)).foregroundStyle(Color.soft).lineLimit(2) }
                    }
                    .animation(.snappy, value: dial.title).clipped()
                    Spacer(minLength: 0)
                    VStack(spacing: 6) {
                        Button(waits ? "…" : "Stop") { asking = "stop" }.font(.system(size: 14, weight: .bold)).foregroundStyle(Color.mint2).buttonStyle(.plain)
                            .padding(.horizontal, 14).frame(height: 36).background(Color.mint2.opacity(0.1), in: Capsule()).overlay(Capsule().stroke(Color.mint2.opacity(0.5))).disabled(waits)
                        if let now = plan.now, !now.skip.isEmpty { skip(["now": now.skip]) { w.skip(["now": now.skip], now.what) } }
                    }
                }
                if let now = plan.now, now.names.count > 1, now.phase != "look" { StepLine(now: now).padding(.vertical, 2).transition(.opacity.combined(with: .move(edge: .top))) }
                ForEach(Array((w.plan?.mine ?? []).prefix(3).enumerated()), id: \.offset) { one in
                    HStack(spacing: 8) {
                        Text(mine(one.element, time.date)).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(one.element.done && one.element.bad ? Color.warm : .white).frame(maxWidth: .infinity, alignment: .leading)
                        if !one.element.skip.isEmpty { skip(["mine": one.element.skip]) { leaving = one.element } }
                    }
                }
                if let gone = plan.skipped {
                    HStack(spacing: 8) {
                        Text("Skipped: " + gone.text).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Color.amber).frame(maxWidth: .infinity, alignment: .leading)
                        skip(["g": gone.skip], "Undo") { w.skip(["g": gone.skip], gone.text, undo: true) }
                    }
                }
                if !next.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 7) {
                            ForEach(next.prefix(10)) { stop in
                                HStack(spacing: 9) {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(stop.at.map { (stop.about ? "~" : "") + clock($0) } ?? "Next").font(.system(size: 13, weight: .bold).monospacedDigit())
                                        Text(stop.text).font(.system(size: 11)).foregroundStyle(stop.tint == nil ? Color.soft : .white.opacity(0.85))
                                    }
                                    .contentShape(Rectangle()).onTapGesture { if let row = w.rows.first(where: { stop.ids.contains($0.id) || stop.ids.contains($0.label) }) { w.open = row.id } }
                                    if !stop.skip.isEmpty { skip(stop.skip) { w.skip(stop.skip, stop.text) } }
                                }
                                .lineLimit(1).padding(.horizontal, 10).padding(.vertical, 7)
                                .background { StepBack(tint: stop.tint) }
                                .overlay { RoundedRectangle(cornerRadius: 11).strokeBorder((stop.tint ?? .white).opacity(stop.tint == nil ? 0.09 : 0.3), style: StrokeStyle(lineWidth: 1, dash: stop.text.contains("tops") ? [4, 3] : [])) }
                                .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .move(edge: .leading).combined(with: .opacity)))
                            }
                        }
                    }
                }
            }
            .padding(13)
            .background(LinearGradient(colors: [Color(hex: 0x14302A), Color(hex: 0x0D1916)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(LinearGradient(colors: [.mint2.opacity(0.55), .mint2.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing)))
            .animation(.snappy(duration: 0.45), value: next.map(\.text)).animation(.snappy, value: plan.now?.names)
        }
    }
    private func skip(_ which: [String: String], _ name: String = "Skip", _ press: @escaping () -> Void) -> some View {
        Button(w.skipping.contains(which) ? "…" : name, action: press).font(.system(size: 12.5, weight: .bold)).foregroundStyle(Color.mint2).buttonStyle(.plain)
            .padding(.horizontal, 11).frame(height: 30).background(Color.mint2.opacity(0.1), in: Capsule()).contentShape(Capsule()).disabled(w.skipping.contains(which))
    }
    private func mine(_ one: Plan.Mine, _ now: Date) -> String {
        "You" + (one.done ? (one.bad ? ", not done" : ", done") : "") + " · " + one.text + (one.wa.map { " · " + $0.say(now) } ?? (one.note.isEmpty ? "" : " · " + one.note))
    }

    /// The day run: Today while its automation is off, and 2-4 days
    @ViewBuilder private var run: some View {
        let mine = w.pc.run?.day == day.key, locked = w.pc.lock?.day == day.key, name = day.rawValue + " run"
        if mine || locked {
            big("Stop " + name, "stop.fill", Color(hex: 0xFFA51F)) { asking = "endrun" }.disabled(waits)
            Text(mine ? (w.pc.run?.stopping == true ? "Stopping…" : "Running" + (w.pc.run.map { $0.city.isEmpty ? "" : ", " + $0.city } ?? "")) : "Locked" + (w.pc.lock?.next.map { ", next at " + clock($0) } ?? "")).font(.footnote).foregroundStyle(Color.soft)
        } else {
            big(name, "play.fill", Color.mint2.opacity(0.16), ink: .mint2) { asking = "run" }.disabled(waits || w.pc.run != nil)
        }
    }
    private func big(_ text: String, _ icon: String, _ fill: Color, ink: Color = .black, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(text, systemImage: icon).font(.system(size: 14.5, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.75).padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .background(fill, in: RoundedRectangle(cornerRadius: 12)).foregroundStyle(ink).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private extension Plan.Stop {
    /// The PC's colour for this kind of step
    var tint: Color? {
        switch kind {
        case "final": return Color(hex: 0xA076FF)
        case "bcg", "city": return Color(hex: 0x428EFF)
        case "best": return Color(hex: 0xF0B43C)
        case "acoff": return Color(hex: 0xFF968E)
        case "acon": return Color(hex: 0x20C46E)
        case "cancel": return Color(hex: 0xC44840)
        default: return nil
        }
    }
}

/// Behind one next step: near black with its colour, as on the PC
private struct StepBack: View {
    let tint: Color?
    var body: some View {
        if let tint {
            ZStack(alignment: .leading) {
                Color(hex: 0x0E1315)
                LinearGradient(colors: [tint.opacity(0.2), tint.opacity(0.06)], startPoint: .leading, endPoint: .trailing)
                Rectangle().fill(tint.opacity(0.7)).frame(width: 3)
            }
            .clipShape(RoundedRectangle(cornerRadius: 11))
        } else { RoundedRectangle(cornerRadius: 11).fill(.white.opacity(0.06)) }
    }
}

// MARK: wlcm activity

struct ActivityPanel: View {
    @Binding var all: Bool
    let short: Bool
    @EnvironmentObject private var w: Watcher
    @State private var shift = ProcessInfo.processInfo.arguments.contains("-shift")

    var body: some View {
        let lines = w.pc.activity.prefix(all ? 100 : 1)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(shift ? "Shift" : "wlcm activity").font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(Color.mint2)
                Spacer()
                Button(shift ? "Activity" : "Shift") { withAnimation(.snappy) { shift.toggle() } }.font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(hex: 0x52C2FF)).buttonStyle(.plain).padding(.trailing, short ? 10 : 0)
                if short, !shift, w.pc.activity.count > 1 { Button(all ? "Show less" : "Show all") { all.toggle() }.font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(hex: 0x52C2FF)).buttonStyle(.plain) }
            }
            if shift {
                TimelineView(.everyMinute) { _ in ShiftBox(shift: w.pc.shift) }
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Color.panel, in: RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.edge))
            } else {
            LazyVStack(alignment: .leading, spacing: 5) {
                if !w.pc.nowLine.isEmpty, w.running.isEmpty {
                    Text("\(Text("Now  ").bold().foregroundStyle(w.pc.nowTone == "off" ? Color.soft : w.pc.nowTone == "warn" ? .amber : .mint2))\(w.pc.nowLine)").font(.system(size: 12.5))
                }
                if lines.isEmpty { Text("No activity yet.").font(.system(size: 12.5)).foregroundStyle(Color.soft) }
                ForEach(lines) { line in item(line).transition(.move(edge: .top).combined(with: .opacity)) }
            }
            .padding(10).frame(maxWidth: .infinity, alignment: .leading).background(Color.panel, in: RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.edge))
            .animation(.snappy, value: lines.first?.at)
            }
        }
    }

    private func item(_ line: LogLine) -> some View {
        let row = line.order.isEmpty ? nil : w.rows.first { $0.label == line.order }
        let color = ["final": Color(hex: 0xD39AF0), "sugg": Color(hex: 0x7CC0FF), "raise": Color(hex: 0xF2D45F), "bc": .mint2, "ac": Color(hex: 0xFFB0A8), "wa": Color(hex: 0x6EE7A0)][line.kind] ?? .white
        return HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(clock(line.at)).foregroundStyle(Color.soft).monospacedDigit()
            if let row { Text("\(row.city) \(row.time)").fontWeight(.semibold).foregroundStyle(Color(hex: 0xE8F4FF)).lineLimit(1).padding(.horizontal, 6).padding(.vertical, 1).background(Color(hex: 0x2979FF).opacity(0.2), in: RoundedRectangle(cornerRadius: 6)) }
            Text(line.what).fontWeight(.semibold).foregroundStyle(color).frame(maxWidth: .infinity, alignment: .leading)
            let tail = line.who.isEmpty ? (line.pc ? "PC" : "") : line.who
            if !tail.isEmpty { Text(tail).foregroundStyle(Color.soft) }
        }
        .font(.system(size: 12)).padding(.leading, 8).overlay(alignment: .leading) { Rectangle().fill(color).frame(width: 2.5) }
        .contentShape(Rectangle()).onTapGesture { if let row { w.open = row.id } }
    }
}

// MARK: one row, in the current app's columns

private let slots: [(name: String, width: CGFloat)] = [("Part.", 52), ("TBO", 54), ("A/C", 50), ("Tags", 62), ("Price", 76), ("Raise", 54), ("Time", 42), ("Car", 58), ("P/D", 34), ("Loc", 24)]

struct TableHead: View {
    var body: some View {
        HStack(spacing: 5) {
            Text("CITY").frame(maxWidth: .infinity, alignment: .leading)
            ForEach(slots, id: \.name) { Text($0.name.uppercased()).frame(width: $0.width, alignment: $0.name == "TBO" ? .center : .leading) }
        }
        .font(.system(size: 10, weight: .medium)).foregroundStyle(Color(hex: 0x71717A)).lineLimit(1).padding(.horizontal, 12)
    }
}

struct RowView: View {
    let row: Row
    var table = false
    var roomy = false // two lines, on the iPad
    var chosen = false
    var job: Plan.Job?
    var back: (() -> Void)?

    var body: some View {
        VStack(spacing: 7) {
            content
            if let late = row.late { LateLine(row: row, late: late) }
        }
            .padding(.leading, 12).padding(.trailing, table ? 12 : 8).padding(.vertical, 8).padding(.bottom, job == nil ? 0 : 13)
            .background { ZStack { chosen ? Color(hex: 0x1F1F24) : Color.panel; if let job { RowFill(job: job).transition(.opacity) } } }
            .overlay(alignment: .bottom) { if let job { RowTab(job: job).transition(.move(edge: .bottom).combined(with: .opacity)) } }
            .overlay(alignment: .leading) { Rectangle().fill(edge).frame(width: 4) }
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(job == nil ? Color.edge : job?.bad == true ? .warm.opacity(0.8) : .mint2.opacity(0.75)))
            .shadow(color: job == nil ? .clear : .mint2.opacity(0.18), radius: 10)
            .animation(.easeInOut(duration: 0.5), value: job?.phase)
            .contentShape(Rectangle())
    }

    @ViewBuilder private var content: some View {
        if table {
            HStack(spacing: 5) {
                VStack(alignment: .leading, spacing: 2) { city.lineLimit(1).minimumScaleFactor(0.8) }.frame(maxWidth: .infinity, alignment: .leading)
                cell(0) { partner }
                tbo.padding(.vertical, 4).frame(width: slots[1].width).background(tboFill, in: Capsule())
                cell(2) { ac }
                cell(3) { tags(Array(row.chips.prefix(1))) }
                cell(4) { price }
                cell(5) { tags(Array(row.raises.prefix(1))) }
                cell(6) { time }
                cell(7) { car }
                cell(8) { side }
                cell(9) { places }
            }
        } else {
            // two lines on one grid: the same width and height in every row, also where a cell is empty
            HStack(alignment: .top, spacing: roomy ? 8 : 5) {
                VStack(alignment: .leading, spacing: 4) { city.lineLimit(2).minimumScaleFactor(0.85).frame(minHeight: 20); tags(row.chips).frame(minHeight: 20) }.frame(maxWidth: .infinity, alignment: .leading)
                pair(roomy ? 60 : 48, .leading) { partner } _: { tags(Array(row.raises.prefix(1))) }
                pair(roomy ? 74 : 60, .leading) { car } _: { price }
                pair(roomy ? 48 : 44, .trailing) { side } _: { ac }
                pair(38, .trailing) { time } _: { places }
                tbo.frame(width: 50, height: 44).background(tboFill, in: RoundedRectangle(cornerRadius: 9))
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// One column of the two-line row
    private func pair(_ width: CGFloat, _ side: Alignment, @ViewBuilder _ top: () -> some View, @ViewBuilder _ bottom: () -> some View) -> some View {
        VStack(spacing: 4) {
            ZStack(alignment: side) { Color.clear; top() }.frame(width: width, height: 20)
            ZStack(alignment: side) { Color.clear; bottom() }.frame(width: width, height: 20)
        }
    }

    /// One column of the table; it keeps its width when it has nothing to show
    private func cell(_ n: Int, @ViewBuilder _ content: () -> some View) -> some View {
        ZStack(alignment: .leading) { Color.clear.frame(height: 1); content() }.frame(width: slots[n].width)
    }

    private var city: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Circle().strokeBorder(row.worked == 1 ? Color.mint2 : row.worked == 2 ? Color(hex: 0xFF8FD5) : Color(hex: 0x71717A), lineWidth: row.worked == 0 ? 1 : 4).frame(width: 8, height: 8)
            Text(row.city).font(.system(size: 15, weight: .bold))
        }
    }
    private var partner: some View {
        Text(row.partner == "Booking.com" ? "B.com" : row.partner).font(.system(size: 12.5)).lineLimit(1)
            .foregroundStyle(row.partner == "Booking.com" ? Color(hex: 0xD58A8A) : row.partner.lowercased().hasPrefix("airbnb") ? Color(hex: 0xD6C27A) : .soft)
    }
    private var car: some View { Text(row.car.isEmpty ? " " : row.car).font(.system(size: 12.5)).foregroundStyle(Color.soft).lineLimit(1).minimumScaleFactor(0.8) }
    private var price: some View {
        Text("\(Text(row.tc + (row.dc.isEmpty ? "" : "·")).foregroundStyle(Color(hex: 0xD4D4D8)))\(Text(row.dc).bold().foregroundStyle(row.dcColor ?? .white))").font(.system(size: 12.5).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.65)
    }
    private var time: some View { Text(row.time).font(.system(size: 13).monospacedDigit()).lineLimit(1) }
    @ViewBuilder private var side: some View {
        if !row.side.isEmpty {
            Text(row.side).font(.system(size: 10.5, weight: .bold)).lineLimit(1).fixedSize().foregroundStyle(row.side == "D" ? Color(hex: 0xD8C29F) : Color(hex: 0xA9D6C7)).padding(.horizontal, 5).padding(.vertical, 1)
                .background(Color.raised, in: RoundedRectangle(cornerRadius: 4)).overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.edge))
        }
    }
    private var places: some View { HStack(spacing: 3) { ForEach(row.places.prefix(2), id: \.self) { Image(systemName: $0).font(.system(size: 11)).foregroundStyle(Color(hex: 0x9FB4D0)) } } }

    /// A/C: the time left; green while it is off ("off" once its time is over, and a press turns it back on 5 minutes later)
    @ViewBuilder private var ac: some View {
        let green = Color(hex: 0x2FBF71)
        if row.acOff {
            if let end = row.acBack {
                let past = -end.timeIntervalSinceNow
                if past > 300, let back { Button("off", action: back).buttonStyle(.plain).font(.system(size: 12, weight: .bold)).foregroundStyle(green).underline() } else {
                    Text(past > 0 ? "off" : short(end)).font(.system(size: 12, weight: .bold)).foregroundStyle(green).lineLimit(1).minimumScaleFactor(0.7)
                }
            } else { Circle().fill(green).frame(width: 9, height: 9) }
        } else if let end = row.ac {
            let minutes = end.timeIntervalSinceNow / 60
            Text(short(end)).font(.system(size: 12, weight: .bold).monospacedDigit()).foregroundStyle(minutes <= 10 ? Color.warm : minutes <= 30 ? Color(hex: 0xFFC163) : Color(hex: 0xE8C46A)).lineLimit(1).minimumScaleFactor(0.7)
        }
    }
    private func short(_ end: Date) -> String {
        let m = max(0, Int(end.timeIntervalSinceNow / 60))
        return m < 60 ? "\(m)m" : "\(m / 60)h" + (m % 60 > 0 ? " \(m % 60)m" : "")
    }

    private var tbo: some View { Text(row.pickup.map(hours) ?? "—").font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(tboInk).lineLimit(1).minimumScaleFactor(0.7) }
    private var edge: Color { [Color(hex: 0x828282), Color(hex: 0xAA1616), Color(hex: 0xFF2D2D), Color(hex: 0xBB8F06)][safe: row.band] ?? .edge }
    private var tboFill: Color { [Color(hex: 0x484848), Color(hex: 0x300000), Color(hex: 0x660A0A), Color(hex: 0x653701)][safe: row.band] ?? Color(hex: 0x27272A) }
    private var tboInk: Color { [Color(hex: 0xD5DBDE), Color(hex: 0xF05252), Color(hex: 0xFF7070), Color(hex: 0xF5C21F)][safe: row.band] ?? .soft }

    @ViewBuilder private func tags(_ list: [Tag]) -> some View {
        if !list.isEmpty { HStack(spacing: 4) { ForEach(Array(list.prefix(2).enumerated()), id: \.offset) { TagView(tag: $0.element) } } }
    }
}

func hours(_ end: Date) -> String {
    let m = max(0, Int(end.timeIntervalSinceNow / 60))
    return String(format: "%d:%02d", m / 60, m % 60)
}
func pastLeft(_ end: Date) -> String { left(end) } // inside TransfersView "left" is something else

struct TagView: View {
    let tag: Tag
    var body: some View {
        Text(tag.text).font(.system(size: 11, weight: .bold)).lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, 5).padding(.vertical, 2)
            .background(color.opacity(0.18), in: RoundedRectangle(cornerRadius: 4)).overlay(RoundedRectangle(cornerRadius: 4).stroke(color.opacity(0.6))).foregroundStyle(color)
    }
    private var color: Color {
        switch tag.type {
        case "final", "hero": return Color(hex: 0xC48AE0)
        case "suggested": return Color(hex: 0xDCC2FF)
        case "best": return Color(hex: 0x6FD16F)
        case "10": return Color(hex: 0xD6AD22)
        case "20", "tc-minus", "minus-tc": return Color(hex: 0xFFB347)
        case "no-tag": return Color(hex: 0xFF4B4B)
        case "dc-tc": return Color(hex: 0x74B8F4)
        case "raised", "raised-save": return Color(hex: 0xF2D45F)
        default: return Color(hex: 0x9DA6AD)
        }
    }
}

/// Puts its views in lines, as many as fit
struct Flow: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { place(proposal.width ?? .infinity, subviews).size }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (n, at) in place(bounds.width, subviews).points.enumerated() { subviews[n].place(at: CGPoint(x: bounds.minX + at.x, y: bounds.minY + at.y), proposal: .unspecified) }
    }
    private func place(_ width: CGFloat, _ views: Subviews) -> (size: CGSize, points: [CGPoint]) {
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0, points: [CGPoint] = []
        for view in views {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += line + spacing; line = 0 }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            line = max(line, size.height)
            widest = max(widest, x - spacing)
        }
        return (CGSize(width: widest, height: y + line), points)
    }
}

// MARK: a transfer's page

struct TransferPage: View {
    let id: String
    @EnvironmentObject private var w: Watcher
    @State private var card: [String: Any]?
    @State private var reading = true
    @State private var cancelling = false
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let row = w.row(id) {
                        top(row)
                        if let d = card?["d2"] as? [String: Any] { details(d, row) } else {
                            RowView(row: row)
                            if reading { Text("Reading \(row.city) \(row.label) from the CRM…").foregroundStyle(Color.soft) } else if error == nil { Text("The PC sent no details for this one.").foregroundStyle(Color.soft) }
                        }
                        if let error { Text(error).foregroundStyle(Color.warm) }
                        if !reading {
                            HStack {
                                Button("Read again") { Task { await read(fresh: true) } }.foregroundStyle(Color(hex: 0x52C2FF))
                                Spacer()
                                Button("Cancel this transfer") { cancelling = true }.foregroundStyle(Color.warm)
                            }
                            .font(.subheadline).buttonStyle(.plain)
                            .confirmationDialog("Cancel \(row.city) \(row.label)?", isPresented: $cancelling, titleVisibility: .visible) {
                                Button("Yes, cancel the transfer", role: .destructive) { Task { w.notice = await w.send("nad", id, row.city) ?? "Sent to the PC: cancel \(row.city)" } }
                                Button("Back", role: .cancel) {}
                            } message: { Text("The transfer is CANCELLED as “No Available driver”, with the note “cancelled as NAD”. This cannot be undone.") }
                        }
                    } else { Text("This transfer is no longer in the list.").foregroundStyle(Color.soft) }
                }
                .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            }
            if w.row(id) != nil { Button("Quickbar") { w.target = id }.buttonStyle(Key(fill: .mint2, ink: .black)).padding(12) }
        }
        .background { if w.wide != true { Color.panel.ignoresSafeArea() } }
        .toolbar { if w.wide != true { Button("Close") { w.open = nil } } }
        .task { await read(fresh: false) }
    }

    private func read(fresh: Bool) async {
        reading = true
        error = nil
        do { card = try await w.read(id, fresh: fresh) } catch is CancellationError { return } catch { self.error = error.localizedDescription }
        reading = false
    }

    private func top(_ row: Row) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(row.city).font(.system(size: 20, weight: .bold))
                HStack(spacing: 6) {
                    Text(row.label).font(.system(size: 12, design: .monospaced)).foregroundStyle(Color.soft)
                    ForEach(Array(row.chips.prefix(2).enumerated()), id: \.offset) { TagView(tag: $0.element) }
                }
            }
            Spacer(minLength: 0)
            if let end = row.pickup {
                Text("in " + hours(end)).font(.system(size: 14, weight: .semibold, design: .monospaced)).foregroundStyle([Color.white, Color(hex: 0xF05252), Color(hex: 0xFF7070), Color(hex: 0xF5C21F)][safe: row.band] ?? .soft)
                    .padding(.horizontal, 11).frame(height: 30).background(Color.edge, in: Capsule())
            }
            if w.wide == true { Button("Close") { w.open = nil }.font(.system(size: 13, weight: .semibold)).buttonStyle(.plain).padding(.horizontal, 11).frame(height: 30).background(Color.ground, in: RoundedRectangle(cornerRadius: 7)).overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.edge)) }
        }
    }

    @ViewBuilder private func details(_ d: [String: Any], _ row: Row) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(row.day == "today" ? "Today" : row.day == "tomorrow" ? "Tomorrow" : "").foregroundStyle(Color.soft)
                    Text(row.time).font(.system(size: 26, weight: .semibold, design: .monospaced))
                }
                stop(text(d["from"]), filled: true)
                stop(text(d["to"]), filled: false)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 5) {
                money("TC", d["tc"], .white)
                money("DC", d["dc"], Color(hex: 0x4FD98A))
                GridRow { Text("Raised").font(.system(size: 11.5)).foregroundStyle(Color.soft); Text(raised(d)).font(.system(size: 15, weight: .semibold, design: .monospaced)).foregroundStyle(Color.amber) }
            }
            .fixedSize()
        }
        Flow {
            ForEach(Array(facts(d, row).enumerated()), id: \.offset) { one in
                Label(one.element.0, systemImage: one.element.1).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(one.element.2).padding(.horizontal, 10).frame(height: 27).background(one.element.2.opacity(0.14), in: Capsule())
            }
        }
        if let late = row.late { LateLine(row: row, late: late, full: true) }
        section("Steps", .mint2) {
            let steps = Steps(d, row)
            Flow {
                ForEach(Array(steps.all.enumerated()), id: \.offset) { one in
                    let done = one.element.done, next = one.offset == steps.next
                    Text((done ? "✓ " : next ? "→ " : "") + one.element.name).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(done ? Color(hex: 0x4FD98A) : next ? .white : .soft)
                        .padding(.horizontal, 10).frame(height: 27).background(done ? Color(hex: 0x4FD98A).opacity(0.13) : next ? Color.mint2.opacity(0.22) : .raised, in: Capsule())
                }
            }
        }
        let said = (d["said"] as? [Any] ?? []).map { text($0) }.filter { !$0.isEmpty }
        if !said.isEmpty { section("Comment", .amber) { Text("There is a \(said.joined(separator: " and a ").lowercased()), read it in the CRM.").font(.subheadline) } }
        section("Notes", Color(hex: 0x74B8F4)) {
            let notes = d["notes"] as? [[String: Any]] ?? []
            if notes.isEmpty { Text("No task notes.").font(.subheadline).foregroundStyle(Color.soft) }
            ForEach(Array(notes.enumerated()), id: \.offset) { line($0.element) }
            if let more = number(d["more"]), more > 0 { Text("+ \(Int(more)) older").font(.footnote).foregroundStyle(Color.soft) }
        }
        let history = d["hist"] as? [[String: Any]] ?? []
        if !history.isEmpty { section("History", .soft) { ForEach(Array(history.enumerated()), id: \.offset) { line($0.element) } } }
        if !text(d["from"]).isEmpty || !text(d["to"]).isEmpty { section("Map", Color(hex: 0x4AA8FF)) { RouteMap(from: text(d["from"]), to: text(d["to"]), city: text(d["city"])) } }
    }

    private func stop(_ place: String, filled: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle().strokeBorder(Color(hex: 0x2FBF71), lineWidth: filled ? 5 : 2).frame(width: 9, height: 9)
            Text(place.isEmpty ? "—" : String(place.split(separator: ",").first ?? "")).font(.system(size: 14)).lineLimit(2)
        }
    }
    private func money(_ name: String, _ value: Any?, _ color: Color) -> some View {
        GridRow { Text(name).font(.system(size: 11.5)).foregroundStyle(Color.soft); Text(number(value).map { ($0 * 10).rounded() / 10 }.map { $0.formatted(.number.grouping(.never)) } ?? "—").font(.system(size: 15, weight: .semibold, design: .monospaced)).foregroundStyle(color) }
    }
    private func raised(_ d: [String: Any]) -> String {
        if let up = number(d["up"]), abs(up) > 0.05 { return (up > 0 ? "+" : "") + up.formatted() + "%" }
        if let tc = number(d["tc"]), let dc = number(d["dc"]), dc > tc { return "DC > TC" }
        return "none"
    }
    private func facts(_ d: [String: Any], _ row: Row) -> [(String, String, Color)] {
        var out: [(String, String, Color)] = []
        let kind = ["P": "pickup", "D": "drop-off", "P+D": "pickup + drop-off"][row.side] ?? ""
        let place = row.places.first.flatMap { ["airplane": "airport", "ferry": "port", "tram": "station"][$0] } ?? ""
        if !(kind + place).isEmpty { out.append(([kind, place].filter { !$0.isEmpty }.joined(separator: " · "), row.places.first ?? "mappin", .soft)) }
        if !text(d["car"]).isEmpty { out.append((text(d["car"]), "car", Color(hex: 0x74B8F4))) }
        if let n = number(d["pax"]) { out.append(("\(Int(n)) pax", "person", .mint2)) }
        if let n = number(d["bags"]) { out.append(("\(Int(n)) bag" + (n == 1 ? "" : "s"), "suitcase", .amber)) }
        if !text(d["seats"]).isEmpty { out.append((text(d["seats"]), "figure.child", .mint2)) }
        let partner = text(d["partner"]).isEmpty ? row.partner : text(d["partner"])
        if !partner.isEmpty { out.append((partner, "building.2", Color(hex: 0xC4A7F5))) }
        if (d["wc"] as? NSNumber)?.boolValue == true { out.append(("Wheelchair", "figure.roll", .warm)) }
        if (d["bulky"] as? NSNumber)?.boolValue == true { out.append(("Bulky luggage", "shippingbox", .warm)) }
        return out
    }
    private func line(_ one: [String: Any]) -> some View {
        let at = number(one["at"]).flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0 / 1000) : nil }
        let when = at.map { Calendar.current.isDateInToday($0) ? clock($0) : $0.formatted(.dateTime.day().month(.abbreviated)) + " " + clock($0) } ?? ""
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(text(one["t"])).font(.system(size: 14)).frame(maxWidth: .infinity, alignment: .leading)
            Text([when, text(one["by"])].filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(Color.soft)
        }
        .padding(.horizontal, 11).padding(.vertical, 8).background(Color.ground, in: RoundedRectangle(cornerRadius: 8)).overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.edge))
    }
    private func section(_ title: String, _ color: Color, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) { Circle().fill(color).frame(width: 6, height: 6); Text(title.uppercased()).font(.system(size: 11, weight: .medium)).kerning(0.8).foregroundStyle(Color.soft) }
            content()
        }
    }
}

/// What was done, from the notes, the tags and the price, and what comes next: the current app's rules
struct Steps {
    var all: [(name: String, done: Bool)] = []
    var next = -1
    init(_ d: [String: Any], _ row: Row) {
        let said = (d["notes"] as? [[String: Any]] ?? []).map { text($0["t"]) }.joined(separator: "\n") + "\n" + row.chips.map(\.text).joined(separator: " · ")
        let up = number(d["up"]) ?? 0
        let group = said.found(#"(?im)\bBC\b[^\n]*?\b(?:group|grp)\b|\bBC\s*(?:&|and|,|/|\+)\s*G\b|^group$|\bsent\s+(?:the\s+)?list\s+to\s+drivers\b"#)
        let final = said.found(#"(?i)\bfinal\s*BC\b"#), bare = said.found(#"(?i)\bBC\b"#), bc = said.without(#"(?i)\bfinal\s*BC\b"#).found(#"(?i)\bBC\b"#)
        all.append(("EM", said.found(#"(?im)^\s*(?:[^\n:]{0,20}:\s*)?em\b"#) || group || final))
        all.append((up > 0.05 ? "Raise +\(Int(up.rounded()))%" : "Raise", up > 0.05 || said.found(#"(?i)\braised\b"#)))
        all.append((group || !bare ? "BC & Group" : "BC", group || bc))
        let best = ("Best drivers", said.found(#"(?i)\bbest\s+drivers?\b"#)), suggested = ("Suggested", said.found(#"(?i)\bsuggested\b"#)), companies = ("Companies", said.found(#"(?i)\bcompan(?:y|ies)\b"#))
        if row.day == "today" {
            for one in [best, suggested, companies] where one.1 { all.append((one.0, true)) }
            all.append(("Final BC", final))
        } else {
            all.append((best.0, best.1)); all.append((suggested.0, suggested.1))
            if companies.1 { all.append((companies.0, true)) }
            if final { all.append(("Final BC", true)) }
        }
        guard text(d["done"]).isEmpty else { return }
        let last = all.lastIndex { $0.done } ?? -1
        next = all.indices.first { !all[$0].done && ($0 > last || $0 == 2) } ?? -1
    }
}

// MARK: History and Watch

private func crm(_ id: String) -> URL { URL(string: "https://crm.welcomepickups.com/admin/transfers/\(Int(id) ?? 0)/details_v3")! }

struct HistoryView: View {
    @Binding var tab: Int
    @EnvironmentObject private var w: Watcher
    @Environment(\.openURL) private var openURL
    @State private var opened: [[String: Any]] = []
    @State private var cancelled: [[String: Any]] = []
    @State private var state = "Reading the history…"
    @State private var all = false
    @State private var words = ""
    @State private var asked = 0 // goes up with each search
    @State private var answered = 0
    @State private var searching = false
    @State private var hits: [[String: Any]]? // nil: no search on screen
    @State private var trouble = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    TextField("Traveller, driver, city or order", text: $words).autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.search).onSubmit { asked += 1 }
                        .onChange(of: words) { if words.isEmpty { asked = 0; hits = nil; trouble = "" } }
                        .padding(12).background(Color.panel, in: RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.edge))
                    if !words.isEmpty { Button("Clear") { words = "" }.foregroundStyle(Color(hex: 0x52C2FF)) }
                }
                if searching { HStack(spacing: 8) { ProgressView(); Text(hits?.isEmpty == false ? "The PC is still reading names…" : "Searching…").foregroundStyle(Color.soft) } }
                if !trouble.isEmpty { Text(trouble).foregroundStyle(Color.warm) }
                if let hits {
                    if hits.isEmpty, !searching, trouble.isEmpty { Text("Nothing found.").foregroundStyle(Color.soft) }
                    ForEach(Array(hits.enumerated()), id: \.offset) { hit($0.element) }
                } else if !state.isEmpty { Text(state).foregroundStyle(Color.soft) } else {
                    Text("Opened on the PC").font(.headline)
                    if opened.isEmpty { Text("No transfer opened yet.").foregroundStyle(Color.soft) }
                    ForEach(Array(opened.prefix(all ? 150 : 25).enumerated()), id: \.offset) { item($0.element, "") }
                    if opened.count > 25 { Button(all ? "Show fewer" : "Show all \(opened.count)") { all.toggle() }.foregroundStyle(Color(hex: 0x52C2FF)) }
                    Text("Auto-cancelled by us today").font(.headline).padding(.top, 10)
                    if cancelled.isEmpty { Text("None yet.").foregroundStyle(Color.soft) }
                    ForEach(Array(cancelled.enumerated()), id: \.offset) { item($0.element, "No Available driver") }
                }
            }
            .padding(14).frame(maxWidth: 760, alignment: .leading).frame(maxWidth: .infinity)
        }
        .task {
            while !Task.isCancelled {
                await read()
                try? await Task.sleep(for: .seconds(10))
            }
        }
        .task(id: asked) { await find() }
        #if DEBUG
        .onAppear { if ProcessInfo.processInfo.arguments.contains("-find") { words = "Smith"; asked = 1 } }
        #endif
    }

    /// The PC searches; the answer comes with /api/thist under this search's own key. What was typed is not kept anywhere here.
    private func find() async {
        let q = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard asked > 0 else { searching = false; answered = 0; return }
        guard asked != answered else { return } // back on this page: the answer is still there
        guard q.count >= 2 else { trouble = "Type at least 2 letters."; return }
        hits = []; trouble = ""; searching = true
        #if DEBUG
        if w.demoing { hits = Demo.hits; return }
        #endif
        let key = String(UUID().uuidString.lowercased().filter { $0 != "-" }.prefix(12))
        do {
            try await Relay.call("/api/command", ["type": "histfind", "q": String(q.prefix(80)), "k": key])
            var missed = 0, reading = true
            for _ in 0..<60 { // 2 minutes at most
                try await Task.sleep(for: .seconds(2))
                do {
                    guard let got = try await Relay.call("/api/thist")["find"] as? [String: Any], text(got["k"]) == key else { continue }
                    try Task.checkCancellation()
                    hits = got["hits"] as? [[String: Any]] ?? []
                    trouble = text(got["bad"])
                    reading = (got["reading"] as? NSNumber)?.boolValue ?? false
                    if !reading || !trouble.isEmpty { reading = false; break }
                } catch { try Task.checkCancellation(); missed += 1; if missed > 3 { throw error } }
            }
            if reading { trouble = "The PC has not finished this search. It needs wlcm 1.8.145 and an open CRM page." }
        } catch {
            if Task.isCancelled { return } // a newer search is on
            trouble = error.localizedDescription
        }
        answered = asked; searching = false
    }

    private func hit(_ one: [String: Any]) -> some View {
        let id = text(one["id"]), row = w.row(id), why = (one["w"] as? [Any] ?? []).map { text($0) }.joined(separator: ", ")
        return Button { if row != nil { tab = 0; w.open = id } else { openURL(crm(id)) } } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(text(one["c"])).fontWeight(.bold)
                    Spacer(minLength: 4)
                    Text(text(one["t"])).monospacedDigit()
                }
                HStack(spacing: 8) {
                    Text([text(one["l"]), text(one["p"])].filter { !$0.isEmpty }.joined(separator: " · "))
                    Spacer(minLength: 4)
                    Text(why).foregroundStyle(Color.mint2)
                }
                .font(.system(size: 12.5)).foregroundStyle(Color.soft)
            }
            .font(.system(size: 14)).lineLimit(1).padding(11).background(Color.panel, in: RoundedRectangle(cornerRadius: 11)).overlay(RoundedRectangle(cornerRadius: 11).stroke(Color.edge)).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func read() async {
        guard !w.demoing else { state = "Made-up transfers have no history."; return }
        do {
            guard let got = try await Relay.call("/api/thist")["hist"] as? [String: Any] else { state = "The PC has not sent it yet."; return }
            opened = got["opened"] as? [[String: Any]] ?? []
            cancelled = got["auto"] as? [[String: Any]] ?? []
            state = ""
        } catch { if opened.isEmpty { state = error.localizedDescription } }
    }

    private func item(_ one: [String: Any], _ fixed: String) -> some View {
        let id = text(one["id"]), row = w.row(id), at = number(one["at"]).map { Date(timeIntervalSince1970: $0 / 1000) }
        let tail = !fixed.isEmpty ? fixed : row.map { [$0.chips.first?.text ?? "", $0.pickup.map { "in " + hours($0) } ?? ""].filter { !$0.isEmpty }.joined(separator: ", ") } ?? "left the list"
        return Button {
            if row != nil, fixed.isEmpty { tab = 0; w.open = id } else { openURL(crm(id)) }
        } label: {
            HStack(spacing: 10) {
                Text(at.map(clock) ?? "").foregroundStyle(Color.soft).monospacedDigit()
                Text(text(one["c"])).fontWeight(.bold)
                Spacer(minLength: 4)
                Text(tail).foregroundStyle(Color.soft)
            }
            .font(.system(size: 14)).lineLimit(1).padding(11).background(Color.panel, in: RoundedRectangle(cornerRadius: 11)).overlay(RoundedRectangle(cornerRadius: 11).stroke(Color.edge)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).opacity(row == nil && fixed.isEmpty ? 0.65 : 1)
    }
}

struct WatchView: View {
    @Binding var tab: Int
    @EnvironmentObject private var w: Watcher

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                section("A/C off", w.pc.acOff, due: "A/C back on now")
                section("Reminders", w.pc.reminders, due: "Due now")
            }
            .padding(14).frame(maxWidth: 760).frame(maxWidth: .infinity)
        }
    }

    private func section(_ title: String, _ items: [PcInfo.Watch], due: String) -> some View {
        Panel {
            Text("\(title) · \(items.count)").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.soft)
            if items.isEmpty { Text("None.").foregroundStyle(Color.soft) }
            ForEach(items) { one in
                let over = (one.end ?? .distantFuture) <= Date()
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(one.end.map { over ? due : left($0) } ?? "").fontWeight(.bold).foregroundStyle(over ? Color.warm : .mint2)
                    Text(one.city + (one.note.isEmpty ? "" : ": " + one.note)).frame(maxWidth: .infinity, alignment: .leading)
                    if one.driver { Text("has a driver").font(.footnote).foregroundStyle(Color.mint2) }
                }
                .contentShape(Rectangle())
                .onTapGesture { if w.row(one.item) != nil { tab = 0; w.open = one.item } else { w.notice = "That transfer is not in the list now." } }
            }
        }
    }
}
