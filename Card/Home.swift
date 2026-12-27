// The Home Screen and Lock Screen widgets. The free Apple account gives the app and its widgets no shared storage, so the widget reads the
// box by itself, with the key that is copied in the app's settings and pasted once in the widget's own settings.
import AppIntents
import SwiftUI
import WidgetKit

struct HomeSetup: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "wlcm"
    static let description = IntentDescription("What needs you on Today, and the day’s counts.")
    @Parameter(title: "Key (wlcm, Settings, Copy the widget key)") var key: String?
}

struct HomeProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> HomeEntry { .sample }
    func snapshot(for setup: HomeSetup, in context: Context) async -> HomeEntry { context.isPreview ? .sample : await HomeReader.read(setup.key) }
    func timeline(for setup: HomeSetup, in context: Context) async -> Timeline<HomeEntry> {
        let entry = await HomeReader.read(setup.key)
        // iOS allows a widget some 40 to 70 refreshes a day; the app adds one when it is opened or something changed
        return Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(20 * 60)))
    }
}

enum HomeReader {
    static func read(_ key: String?) async -> HomeEntry {
        let key = (key ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return HomeEntry(state: .setup) }
        do {
            async let a = get("/api/state", key), b = get("/api/list", key)
            let (state, list) = try await (a, b)
            return entry(state, list)
        } catch { return HomeEntry(state: .failed((error as? Refused) != nil ? "Paste a new key" : "No connection")) }
    }
    struct Refused: Error {}
    private static func get(_ path: String, _ key: String) async throws -> [String: Any] {
        var request = URLRequest(url: URL(string: "https://wlcm.eserris.com" + path)!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        if (response as? HTTPURLResponse)?.statusCode == 401 { throw Refused() }
        guard let out = try JSONSerialization.jsonObject(with: data) as? [String: Any], out["ok"] as? Bool == true else { throw URLError(.badServerResponse) }
        return out
    }
    private static func number(_ value: Any?) -> Double? { (value as? NSNumber)?.doubleValue ?? Double(value as? String ?? "") }

    /// The same rules as the app's "need you" box: A/C with 10 minutes or less, and no tag yet while the automation is off
    static func entry(_ state: [String: Any], _ list: [String: Any]) -> HomeEntry {
        let s = state["state"] as? [String: Any] ?? [:], status = s["status"] as? [String: Any] ?? [:], l = list["list"] as? [String: Any] ?? [:]
        let box = number(state["now"]) ?? Date().timeIntervalSince1970 * 1000, skew = Date().timeIntervalSince1970 * 1000 - box, at = number(l["at"]) ?? box
        let auto = status["ta"] as? [String: Any]
        var out = HomeEntry()
        out.pcOn = box - (number(s["at"]) ?? 0) < 60000
        out.automation = (auto?["on"] as? NSNumber)?.boolValue ?? false
        let moment: (Any?) -> Date? = { value in number(value).map { Date(timeIntervalSince1970: (at + $0 * 60000 + skew) / 1000) } }
        for row in l["rows"] as? [[String: Any]] ?? [] where row["d"] as? String == "today" {
            let id = (row["id"] as? String) ?? (row["id"] as? NSNumber)?.stringValue ?? "", city = row["c"] as? String ?? ""
            let bare = number(row["n"]) == 1 || (row["tg"] as? [[Any]] ?? []).contains { $0.count > 1 && $0[1] as? String == "no-tag" }
            out.open += 1
            if bare { out.untagged += 1 }
            guard let pickup = moment(row["m"]), pickup > Date() else { continue }
            if number(row["ao"]) != 1, let ac = moment(row["a"]), ac > Date(), ac.timeIntervalSinceNow <= 600 { out.items.append(.init(id: id, city: city, what: "A/C", end: ac)) } else if bare, !out.automation { out.items.append(.init(id: id, city: city, what: "No tag yet")) }
        }
        if out.automation { for one in auto?["needs"] as? [[String: Any]] ?? [] { out.items.append(.init(id: one["id"] as? String ?? "", city: one["city"] as? String ?? "", what: one["what"] as? String ?? "")) } }
        out.items.sort { ($0.end ?? .distantFuture) < ($1.end ?? .distantFuture) }
        if let v = l["vol"] as? [String: Any] { out.all = number(v["v"]).map(Int.init); out.covered = number(v["c"]).map(Int.init) }
        return out
    }
}

struct HomeWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "home", intent: HomeSetup.self, provider: HomeProvider()) { HomeWidgetView(e: $0).containerBackground(Color(hex: 0x111113), for: .widget) }
            .configurationDisplayName("wlcm").description("What needs you on Today, and the day’s counts.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

struct HomeWidgetView: View {
    let e: HomeEntry
    @Environment(\.widgetFamily) private var family
    var body: some View { HomeFace(e: e, family: family) }
}
