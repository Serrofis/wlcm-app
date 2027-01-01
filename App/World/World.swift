// The World page of the Overview site, built into the app: what is going on in the cities with transfers today or tomorrow.
// It comes from the box's other address, which answers over Tailscale only. Read only: nothing is sent, and there is no key.
import SwiftUI

struct World {
    struct City: Identifiable {
        var id = "", name = ""
        var at: (lat: Double, lon: Double)?
        var rides = [0, 0], open = [0, 0]
        var level = GlobeSpot.Level.none
        var checked: Date?
        var weather: [(day: String, wind: Double, rain: Double, snow: Bool)] = []
        static func bad(_ x: (day: String, wind: Double, rain: Double, snow: Bool)) -> Bool { x.wind >= 17 || x.rain >= 60 || x.snow }
    }
    struct Event: Identifiable {
        var id = 0
        var cities: [String] = []
        var red = false
        var kind = "", name = "", what = "", place = "", when = "", source = ""
        var link: URL?
        var rides = 0, open = 0
        var said: Date?
    }
    struct Post: Identifiable { var id = 0; var title = "", text = ""; var said: Date? }

    var cities: [City] = [], events: [Event] = [], posts: [Post] = []
    var spots: [GlobeSpot] = []
    var title = "", line = "", trouble = "", fresh = false
    var today = ""

    static let levels: [(level: GlobeSpot.Level, name: String)] = [(.red, "In trouble"), (.amber, "Keep an eye on"), (.ok, "Nothing found"), (.no, "Not checked"), (.none, "No transfers")]
    private static let kinds = ["closure": "Roads closed", "strike": "Strike", "weather": "Weather", "disaster": "Disaster", "airport": "Airport", "unrest": "Unrest", "other": "Other"]

    init(_ d: [String: Any]) {
        let yes: (Any?) -> Bool = { ($0 as? NSNumber)?.boolValue ?? false }
        let moment: (Any?) -> Date? = { number($0).flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0 / 1000) : nil } }
        let pair: (Any?) -> [Int] = { value in let a = (value as? [Any] ?? []).map { Int(number($0) ?? 0) }; return a.count == 2 ? a : [0, 0] }
        today = text(d["today"]); fresh = yes(d["fresh"]); trouble = text(d["err"])

        var mass: [String: Double] = [:] // per city: the transfers its largest trouble touches
        for e in d["ev"] as? [[String: Any]] ?? [] {
            var one = Event(id: Int(number(e["i"]) ?? 0), cities: (e["c"] as? [Any] ?? []).map { text($0) }, red: text(e["lv"]) == "red")
            one.kind = World.kinds[text(e["k"])] ?? "Event"
            one.name = text(e["n"]); one.what = text(e["what"]); one.place = text(e["where"]); one.source = text(e["src"])
            one.when = World.when(text(e["from"]), text(e["to"]), text(e["a"]), text(e["z"]), today)
            one.link = URL(string: text(e["url"])).flatMap { ["http", "https"].contains($0.scheme ?? "") ? $0 : nil }
            one.rides = Int(number(e["tr"]) ?? 0); one.said = moment(e["said"])
            for row in e["q"] as? [[Any]] ?? [] {
                var all = 0.0
                for day in row.dropFirst() { if let day = day as? [Any], day.count > 1 { let open = number(day[1]) ?? 0; all += (number(day[0]) ?? 0) + open; one.open += Int(open) } }
                if one.red, let id = row.first { mass[text(id)] = max(mass[text(id)] ?? 0, all) }
            }
            events.append(one)
        }
        let most = max(1, mass.values.max() ?? 1)

        for c in d["cities"] as? [[String: Any]] ?? [] {
            var one = City(id: text(c["id"]), name: text(c["n"]), rides: pair(c["t"]), open: pair(c["u"]), checked: moment(c["ck"]))
            if let lat = number(c["la"]), let lon = number(c["lo"]) { one.at = (lat, lon) }
            one.weather = (c["wx"] as? [[Any]] ?? []).filter { $0.count > 3 }.map { (day: text($0[0]), wind: number($0[1]) ?? 0, rain: number($0[2]) ?? 0, snow: number($0[3]) == 1) }
            let said = text(c["lv"])
            one.level = said == "red" ? .red : said == "amber" || one.weather.contains(where: City.bad) ? .amber : one.checked != nil ? .ok : one.rides[0] + one.rides[1] > 0 ? .no : .none
            cities.append(one)
            if let at = one.at { spots.append(GlobeSpot(id: one.id, name: one.name, lat: at.lat, lon: at.lon, level: one.level, rides: one.rides[0], heavy: ((mass[one.id] ?? 0) / most).squareRoot())) }
        }
        posts = (d["posts"] as? [[String: Any]] ?? []).map { Post(id: Int(number($0["i"]) ?? 0), title: text($0["title"]), text: text($0["text"]), said: moment($0["said"])) }

        let red = cities.filter { $0.level == .red }.count
        title = !fresh ? "Waiting for the next scan" : red == 0 ? "No city in trouble" : red == 1 ? "1 city in trouble" : "\(red) cities in trouble"
        if let at = moment(d["at"]) {
            let busy = yes(d["busy"]), again = moment(d["re"]).map { ", the red and the busiest cities again " + World.time($0) } ?? ""
            let go = cities.filter { $0.rides[0] + $0.rides[1] > 0 }
            line = (busy ? "Scanning now, \(Int(number(d["done"]) ?? 0)) of \(Int(number(d["of"]) ?? 0)) searches done" : "Scanned " + World.time(at) + again)
                + ". \(go.filter { $0.checked != nil }.count) of the \(go.count) cities with transfers today or tomorrow were checked."
        } else { line = "The box has not scanned yet. It does so every night, for 7:00." }
    }

    func city(_ id: String?) -> City? { id.flatMap { id in cities.first { $0.id == id } } }
    func name(_ id: String) -> String { city(id)?.name ?? "" }
    func count(_ level: GlobeSpot.Level) -> Int { cities.filter { $0.level == level }.count }
    func weather(_ c: City, bad: Bool = false) -> [String] {
        c.weather.filter { !bad || City.bad($0) }.map { "\($0.day == today ? "Today" : "Tomorrow"): wind to \(Int(($0.wind * 3.6).rounded())) km/h, \($0.rain.formatted(.number.precision(.fractionLength(0...1)))) mm of rain\($0.snow ? ", heavy snow" : "")" }
    }

    /// 06:31, or with its day when that is not today
    static func time(_ at: Date) -> String { Calendar.current.isDateInToday(at) ? clock(at) : at.formatted(Date.FormatStyle(locale: Locale(identifier: "en_GB")).weekday(.abbreviated)) + " " + clock(at) }
    /// "Today, 15:00 to 21:00 local time"
    private static func when(_ from: String, _ to: String, _ a: String, _ z: String, _ today: String) -> String {
        func day(_ x: String) -> String { x == today ? "today" : x == next(today) ? "tomorrow" : Board.day(x) }
        var s: String
        if from == to || to.isEmpty {
            s = day(from)
            if !a.isEmpty { s += ", " + a + (z.isEmpty ? " on" : " to " + z) } else if !z.isEmpty { s += ", until " + z }
        } else { s = day(from) + (a.isEmpty ? "" : " " + a) + " to " + day(to) + (z.isEmpty ? "" : " " + z) }
        return s.prefix(1).uppercased() + s.dropFirst() + (a.isEmpty && z.isEmpty ? "" : " local time")
    }
    private static func next(_ iso: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = Calendar(identifier: .gregorian); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyy-MM-dd"
        return f.date(from: iso).map { f.string(from: $0.addingTimeInterval(86400)) } ?? ""
    }

    static func read() async throws -> World {
        var request = URLRequest(url: URL(string: "https://overview.eserris.com/api/world")!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200, let d = try? JSONSerialization.jsonObject(with: data) as? [String: Any], d["cities"] != nil else { throw URLError(.badServerResponse) }
        return World(d)
    }
}

struct WorldView: View {
    @EnvironmentObject private var w: Watcher
    @Environment(\.scenePhase) private var phase
    @AppStorage("globeLook") private var look = GlobeLook.night
    @AppStorage("globeTrouble") private var trouble = TroubleLook.area
    @StateObject private var cam = GlobeCamera()
    @State private var world: World? = WorldView.last
    @State private var chosen: String?
    @State private var problem = ""
    @State private var edited: [Int: String] = [:]
    @State private var copied: Int?
    private static var last: World? // kept while the app runs, so that coming back shows it at once

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= 900
            ScrollViewReader { page in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if !problem.isEmpty { Text(problem).font(.footnote).foregroundStyle(Color.amber).fixedSize(horizontal: false, vertical: true) }
                        if let world {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(world.title).font(.system(size: 22, weight: .bold)).id("top")
                                Text(world.line + (world.trouble.isEmpty ? "" : " " + world.trouble)).font(.system(size: 13)).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true)
                            }
                            if wide {
                                HStack(alignment: .top, spacing: 12) {
                                    globe(world, page).frame(width: min(620, geo.size.width * 0.52))
                                    VStack(alignment: .leading, spacing: 10) { side(world, page) }.frame(maxWidth: .infinity, alignment: .leading)
                                }
                            } else { globe(world, page); side(world, page) }
                            posts(world, wide ? 2 : 1)
                            weather(world, page)
                            Text("Forecast by MET Norway. Night photo by NASA. Coasts by Natural Earth.").font(.system(size: 11.5)).foregroundStyle(Color.soft)
                        } else if problem.isEmpty { HStack(spacing: 8) { ProgressView(); Text("Reading the world…").foregroundStyle(Color.soft) } }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 10).frame(maxWidth: 1240).frame(maxWidth: .infinity)
                }
            }
        }
        .task(id: phase) { if phase == .active { await follow() } }
    }

    private func follow() async {
        #if DEBUG
        if w.demoing {
            let args = ProcessInfo.processInfo.arguments
            look = args.contains("-worlddots") ? .dots : args.contains("-worldplain") ? .dark : .night
            trouble = args.contains("-worlddots") ? .cols : args.contains("-worldplain") ? .pulse : .area
            world = World(Demo.world)
            if args.contains("-worldcity") { pick("9001") }
            return
        }
        #endif
        while !Task.isCancelled {
            do { world = try await World.read(); Self.last = world; problem = "" } catch {
                if Task.isCancelled { return }
                problem = "The Overview site does not answer. It is only reachable with Tailscale on, on this \(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone")." + (world == nil ? "" : " Below is what was read before.")
            }
            try? await Task.sleep(for: .seconds(problem.isEmpty ? 60 : 10))
        }
    }

    private func pick(_ id: String?) {
        withAnimation(.snappy) { chosen = id }
        if let at = world?.city(id)?.at { cam.show(at.lat, at.lon) }
    }

    // MARK: the globe and what belongs to it

    private func globe(_ world: World, _ page: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            GlobePicture(cam: cam, spots: world.spots, look: look, trouble: trouble, chosen: chosen) { if let id = $0 { pick(id) } }
                .overlay(alignment: .bottomTrailing) {
                    HStack(spacing: 6) {
                        round("minus", "Further") { cam.closer(1 / 1.6) }
                        round("plus", "Closer") { cam.closer(1.6) }
                    }
                }
                .overlay(alignment: .bottomLeading) { round("globe", "Whole earth") { chosen = nil; cam.whole() } }
                .id("globe")
            VStack(alignment: .leading, spacing: 6) {
                Picker("Globe", selection: $look) { ForEach(GlobeLook.allCases) { Text($0.name).tag($0) } }.pickerStyle(.segmented)
                Picker("Trouble", selection: $trouble) { ForEach(TroubleLook.allCases) { Text($0.name).tag($0) } }.pickerStyle(.segmented)
            }
            Flow(spacing: 12) {
                ForEach(World.levels, id: \.name) { one in
                    HStack(spacing: 5) { Circle().fill(GlobeSpot.colors[one.level] ?? .gray).frame(width: 9, height: 9); Text("\(one.name) \(world.count(one.level))") }
                }
            }
            .font(.system(size: 11.5)).foregroundStyle(Color.soft)
        }
        .padding(12).background(Color.panel, in: RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.edge))
    }
    private func round(_ icon: String, _ name: String, _ press: @escaping () -> Void) -> some View {
        Button(action: press) { Image(systemName: icon).font(.system(size: 15, weight: .bold)).foregroundStyle(Color.mint2).frame(width: 40, height: 40).background(Color.raised.opacity(0.85), in: Circle()).overlay(Circle().stroke(Color.edge)) }
            .buttonStyle(.plain).accessibilityLabel(name)
    }

    // MARK: in words

    @ViewBuilder private func side(_ world: World, _ page: ScrollViewProxy) -> some View {
        if let city = world.city(chosen) {
            let events = world.events.filter { $0.cities.contains(city.id) }, open = city.open[0] + city.open[1]
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(city.name).font(.system(size: 19, weight: .bold)).foregroundStyle(.white)
                    Spacer()
                    Button("All alerts") { withAnimation(.snappy) { chosen = nil } }.font(.system(size: 14, weight: .semibold)).foregroundStyle(Color(hex: 0x52C2FF)).buttonStyle(.plain)
                }
                let state = World.levels.first { $0.level == city.level }?.name ?? ""
                Text("\(Text(state).foregroundStyle(GlobeSpot.colors[city.level] ?? .gray).bold())\(city.checked.map { ", checked " + World.time($0) } ?? ""). \(city.rides[0]) transfers today, \(city.rides[1]) tomorrow\(open > 0 ? ", \(open) unassigned" : "").")
                ForEach(world.weather(city), id: \.self) { Text($0) }
                if events.isEmpty { Text(city.checked != nil ? "The scan found nothing that disturbs transfers here." : city.rides[0] + city.rides[1] > 0 ? "The scan could not check this city, so something may be going on." : "No transfers today or tomorrow, so the news was not searched.").foregroundStyle(.white) }
            }
            .font(.system(size: 13.5)).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true)
            .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Color.panel, in: RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.edge))
            ForEach(events) { card($0, world, page) }
        } else {
            let red = world.events.filter(\.red), amber = world.events.filter { !$0.red }
            if world.events.isEmpty {
                Text(world.fresh ? "Nothing found" : "No scan yet").font(.headline)
                Text(world.fresh ? "The scan found nothing that disturbs transfers today or tomorrow." : "The box scans the cities every night, and the report is here at 7:00.").font(.system(size: 13.5)).foregroundStyle(Color.soft)
            }
            if !red.isEmpty { Text("In trouble").font(.headline); ForEach(red) { card($0, world, page) } }
            if !amber.isEmpty { Text("Keep an eye on").font(.headline); ForEach(amber) { card($0, world, page) } }
        }
    }

    private func card(_ one: World.Event, _ world: World, _ page: ScrollViewProxy) -> some View {
        let color = GlobeSpot.colors[one.red ? .red : .amber] ?? .red
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(one.name).font(.system(size: 15.5, weight: .bold)).foregroundStyle(.white)
                Spacer(minLength: 4)
                Text(one.kind).font(.system(size: 11, weight: .bold)).foregroundStyle(color).lineLimit(1).fixedSize().padding(.horizontal, 7).padding(.vertical, 2).background(color.opacity(0.14), in: Capsule())
            }
            Flow(spacing: 6) {
                ForEach(one.cities.prefix(8), id: \.self) { id in
                    Button(world.name(id)) { pick(id); withAnimation { page.scrollTo("globe", anchor: .top) } }.font(.system(size: 12.5, weight: .semibold)).foregroundStyle(chosen == id ? Color.black : .mint2).buttonStyle(.plain)
                        .padding(.horizontal, 9).padding(.vertical, 4).background(chosen == id ? Color.mint2 : .mint2.opacity(0.1), in: Capsule())
                }
                if one.cities.count > 8 { Text("and \(one.cities.count - 8) more").font(.system(size: 12.5)).foregroundStyle(Color.soft) }
            }
            Text(one.what).foregroundStyle(.white)
            Text(one.when + (one.place.isEmpty ? "" : ". " + one.place))
            Text(one.rides == 0 ? "No transfers in those hours." : "\(Text("\(one.rides)").bold().foregroundStyle(.white)) transfers in \(one.cities.count > 1 ? "these cities" : "the city") in those hours\(one.open > 0 ? Text(", \(one.open) unassigned").bold().foregroundStyle(Color.warm) : Text("")).")
            HStack(spacing: 10) {
                if let link = one.link { Link(one.source.isEmpty ? "Source" : one.source, destination: link).foregroundStyle(Color(hex: 0x52C2FF)) }
                if let said = one.said { Text("In #impactful-events since \(World.time(said))") }
            }
        }
        .font(.system(size: 13.5)).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true)
        .padding(12).padding(.leading, 4).frame(maxWidth: .infinity, alignment: .leading).background(Color.panel)
        .overlay(alignment: .leading) { Rectangle().fill(color).frame(width: 4) }
        .clipShape(RoundedRectangle(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.edge))
    }

    @ViewBuilder private func posts(_ world: World, _ columns: Int) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Posts for #impactful-events").font(.headline)
            Text(world.posts.isEmpty ? (world.fresh ? "Nothing red that touches your transfers, so there is no post to write." : "The posts come with the next scan.")
                : "Written from what the scan found, with your transfers counted now. Check the source, change what you like, then copy. Nothing is sent from here.").font(.system(size: 13)).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 6)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: columns), spacing: 10) {
            ForEach(world.posts) { post in
                Panel {
                    HStack {
                        Text(post.title).font(.system(size: 15, weight: .bold)).lineLimit(2)
                        Spacer(minLength: 6)
                        Button(copied == post.id ? "Copied" : "Copy") {
                            UIPasteboard.general.string = edited[post.id] ?? post.text
                            copied = post.id
                            Task { try? await Task.sleep(for: .seconds(2)); if copied == post.id { copied = nil } }
                        }
                        .font(.system(size: 14, weight: .bold)).foregroundStyle(.black).buttonStyle(.plain).padding(.horizontal, 14).frame(height: 34).background(Color.mint2, in: Capsule())
                    }
                    if let said = post.said { Text("This city is already in #impactful-events since \(World.time(said)). Look there first.").font(.system(size: 13)).foregroundStyle(Color.amber).fixedSize(horizontal: false, vertical: true) }
                    TextField("", text: Binding(get: { edited[post.id] ?? post.text }, set: { edited[post.id] = $0 }), axis: .vertical).font(.system(size: 13.5)).lineLimit(4...24)
                        .padding(10).background(Color.raised, in: RoundedRectangle(cornerRadius: 10))
                }
            }
        }
    }

    @ViewBuilder private func weather(_ world: World, _ page: ScrollViewProxy) -> some View {
        let bad = world.cities.filter { $0.weather.contains(where: World.City.bad) }
        if !bad.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                Text("Bad weather in the forecast").font(.headline)
                Text("A forecast, not an official warning. From wind of 61 km/h, 60 mm of rain in a day, or heavy snow.").font(.system(size: 13)).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 6)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 10, alignment: .top)], spacing: 10) {
                ForEach(bad) { city in
                    Button { pick(city.id); withAnimation { page.scrollTo("globe", anchor: .top) } } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(city.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(.white)
                            ForEach(world.weather(city, bad: true), id: \.self) { Text($0).font(.system(size: 12.5)).foregroundStyle(Color.soft) }
                        }
                        .padding(11).frame(maxWidth: .infinity, alignment: .leading).background(Color.panel, in: RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.edge)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
