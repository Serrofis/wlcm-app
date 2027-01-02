import ActivityKit
import AlarmKit
import AppIntents
import SwiftUI
import UIKit
import UserNotifications

@MainActor enum Alerts {
    private static var center: UNUserNotificationCenter { .current() }

    /// The iPhone rings, the iPad shows it silently, unless changed in the app.
    static var sound: Bool {
        get { UserDefaults.standard.object(forKey: "sound") as? Bool ?? (UIDevice.current.userInterfaceIdiom == .phone) }
        set { UserDefaults.standard.set(newValue, forKey: "sound") }
    }

    /// Urgent: a new transfer with pickup in under 3 hours. It has its own long, loud tone.
    static func urgent(_ row: Row) -> Bool { row.pickup.map { $0.timeIntervalSinceNow < 3 * 3600 } ?? false }

    /// Urgent ones also ring through Apple's alarm system, which silent mode and Focus do not stop. Off until switched on.
    static var ring: Bool {
        get { UserDefaults.standard.bool(forKey: "ring") }
        set { UserDefaults.standard.set(newValue, forKey: "ring") }
    }
    static func mayRing() async -> Bool { (try? await AlarmManager.shared.requestAuthorization()) == .authorized }

    private static func alarm(_ title: String, _ item: String, after: TimeInterval) {
        guard ring else { return }
        Task {
            do {
                let open = AlarmButton(text: "Open", textColor: .white, systemImageName: "arrow.up.forward.app")
                let name = LocalizedStringResource(stringLiteral: title)
                let alert: AlarmPresentation.Alert
                if #available(iOS 26.1, *) {
                    alert = AlarmPresentation.Alert(title: name, secondaryButton: open, secondaryButtonBehavior: .custom)
                } else { // iOS 26.0 wants its stop button spelled out
                    alert = AlarmPresentation.Alert(title: name, stopButton: AlarmButton(text: "Stop", textColor: .white, systemImageName: "stop.fill"), secondaryButton: open, secondaryButtonBehavior: .custom)
                }
                let look = AlarmAttributes<NoData>(presentation: AlarmPresentation(alert: alert), tintColor: Color(hex: 0xFF6B5E))
                _ = try await AlarmManager.shared.schedule(id: UUID(), configuration: .alarm(
                    schedule: .fixed(Date().addingTimeInterval(after + 2)), attributes: look, secondaryIntent: OpenTransfer(item), sound: .named("urgent.wav")))
            } catch { Watcher.shared.note("The alarm did not ring: \(error.localizedDescription)") }
        }
    }

    static func register() {
        let act: (String, String, UNNotificationActionOptions) -> UNNotificationAction = { UNNotificationAction(identifier: $0, title: $1, options: $2) }
        let quick = act("quick", "Quickbar", [.foreground]), later = act("later", "Remind me in 10 minutes", [])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: "NEW", actions: [act("bcg", "BC & Group", []), quick, later], intentIdentifiers: []),
            UNNotificationCategory(identifier: "SURE", actions: [act("yes", "Yes, send BC & Group", [.authenticationRequired]), act("no", "Not now", [])], intentIdentifiers: []),
            UNNotificationCategory(identifier: "PC", actions: [act("wake", "Wake PC", [.authenticationRequired])], intentIdentifiers: [])
        ])
    }

    static func ask() async { _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge]) }

    private static func post(_ id: String, _ title: String, _ body: String, category: String = "", info: [String: Any] = [:], silent: Bool = false, urgent: Bool = false, after: TimeInterval = 0) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.categoryIdentifier = category
        content.userInfo = info
        content.threadIdentifier = "wlcm"
        if sound && urgent { content.sound = UNNotificationSound(named: UNNotificationSoundName("urgent.wav")) } else if sound && !silent { content.sound = .default }
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: after > 0 ? UNTimeIntervalNotificationTrigger(timeInterval: after, repeats: false) : nil))
    }

    static func info(_ row: Row) -> [String: Any] {
        let hot = urgent(row)
        var bits: [String] = [row.partner, row.car, row.noTag ? "no tag yet" : (row.tags.first ?? "")]
        if hot, let pickup = row.pickup { bits.insert("pickup in " + left(pickup), at: 0) }
        let title = (hot ? "Urgent: " : "New: ") + row.city + ", " + row.time
        let body = bits.filter { !$0.isEmpty }.joined(separator: " · ")
        return ["item": row.id, "city": row.city, "time": row.time, "price": row.price,
                "title": title,
                "body": body,
                "pickup": row.pickup?.timeIntervalSince1970 ?? 0.0, "ac": row.ac?.timeIntervalSince1970 ?? 0.0]
    }

    static func new(_ rows: [Row], silent: Bool) {
        let hot = rows.filter { urgent($0) }
        if rows.count >= 3 {
            let title = "\(rows.count) new on Today" + (hot.isEmpty ? "" : ", \(hot.count) urgent")
            post("new-many", title, (hot + rows.filter { !urgent($0) }).map { "\($0.city) \($0.time)" }.joined(separator: ", "), silent: silent, urgent: !hot.isEmpty)
            if !hot.isEmpty { alarm(title, hot[0].id, after: 0) }
        } else {
            for row in rows {
                let i = info(row)
                post("new-" + row.id, text(i["title"]), text(i["body"]), category: "NEW", info: i, silent: silent, urgent: urgent(row))
                if urgent(row) { alarm(text(i["title"]), row.id, after: 0) }
            }
        }
    }

    static func later(_ info: [AnyHashable: Any]) {
        let item = text(info["item"])
        let keep = Dictionary(uniqueKeysWithValues: info.compactMap { key, value in (key as? String).map { ($0, value) } })
        post("later-" + item, "Still waiting: \(text(info["city"])), \(text(info["time"]))", text(info["price"]), category: "NEW", info: keep, after: 600)
    }

    /// The transfer is dealt with, or left the list.
    static func drop(_ item: String) {
        center.removePendingNotificationRequests(withIdentifiers: ["later-" + item])
        center.removeDeliveredNotifications(withIdentifiers: ["new-" + item, "later-" + item, "sure-" + item])
    }

    static func say(_ id: String, _ title: String, _ body: String, category: String = "") { post(id, title, body, category: category) }

    /// Pushed forward at every check: it only ever shows when the checks have stopped.
    private static var pushed = Date.distantPast
    static func watchdog(_ on: Bool) {
        if on && Date().timeIntervalSince(pushed) < 30 { return }
        pushed = on ? Date() : .distantPast
        center.removePendingNotificationRequests(withIdentifiers: ["asleep"])
        center.removeDeliveredNotifications(withIdentifiers: ["asleep"])
        if on { post("asleep", "wlcm stopped checking", "No check for 6 minutes, so new transfers do not reach you. Open it to go on.", after: 360) }
    }

    /// Two minutes into a shift: it only shows when the app was not opened by then
    private static var shiftAt: Date?
    static func shift(_ start: Date?) {
        guard start != shiftAt else { return }
        shiftAt = start
        center.removePendingNotificationRequests(withIdentifiers: ["shift"])
        guard let start, start.timeIntervalSinceNow > 0 else { return }
        post("shift", "Your shift has started", "wlcm does not check yet. Open it once, then the alerts come.", after: start.timeIntervalSinceNow + 120)
    }

    /// Free signing runs out after 7 days: told two days before.
    static var signedUntil: Date? {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"), let data = try? Data(contentsOf: url),
              let a = data.range(of: Data("<plist".utf8)), let b = data.range(of: Data("</plist>".utf8)), a.lowerBound < b.upperBound,
              let plist = try? PropertyListSerialization.propertyList(from: data[a.lowerBound..<b.upperBound], format: nil) as? [String: Any] else { return nil }
        return plist["ExpirationDate"] as? Date
    }
    static func expiry() {
        center.removePendingNotificationRequests(withIdentifiers: ["expiry"])
        guard let end = signedUntil else { return }
        let left = end.timeIntervalSinceNow - 2 * 86400
        if left > 60 { post("expiry", "Load wlcm again with Sideloadly", "Its signing runs out \(end.formatted(.dateTime.weekday(.wide).hour().minute())). After that it does not open.", after: left) }
    }

    /// A made-up transfer, to try the alert and its buttons. Its buttons send nothing.
    static func test(urgent hot: Bool) {
        var row = Row()
        row.id = "test"; row.city = "Rome"; row.time = "15:30"; row.partner = "Airbnb"; row.car = "Sedan"; row.price = "60€ · 44€"; row.noTag = true
        row.pickup = Date().addingTimeInterval(hot ? 7800 : 13740); row.ac = Date().addingTimeInterval(720)
        var i = info(row)
        i["title"] = "Test: \(text(i["title"]))"
        post("new-test", text(i["title"]), text(i["body"]), category: "NEW", info: i, urgent: hot, after: 5)
        if hot { alarm(text(i["title"]), "", after: 5) }
    }

    static func act(_ action: String, _ info: [AnyHashable: Any]) async {
        let item = text(info["item"]), city = text(info["city"])
        switch action {
        case "bcg": // only when the alert's own "Sure?" did not open
            post("sure-" + item, "Sure? BC & Group for \(city)", "Hold this to answer.", category: "SURE", info: Dictionary(uniqueKeysWithValues: info.compactMap { key, value in (key as? String).map { ($0, value) } }))
        case "yes":
            if item == "test" { say("test-done", "Test: nothing was sent", "On a real transfer, BC & Group goes to the PC now."); return }
            let error = await Watcher.shared.send("bcg", item, city)
            if let error { say("failed-" + item, "Not sent: BC & Group for \(city)", error) } else { drop(item) }
        case "later":
            later(info)
            if item != "test" { await Watcher.shared.snooze(item, alert: false) }
        case "wake":
            do { try await Relay.send("wake", "") } catch { say("failed-wake", "The PC was not woken", error.localizedDescription) }
        case "quick", UNNotificationDefaultActionIdentifier:
            if !item.isEmpty && item != "test" { Watcher.shared.target = item }
        default: break
        }
    }
}

nonisolated struct NoData: AlarmMetadata {}

/// The alarm's Open button: the app comes to the front on that transfer.
struct OpenTransfer: LiveActivityIntent {
    static let title: LocalizedStringResource = "Open the transfer"
    static let isDiscoverable = false
    static let openAppWhenRun = true

    @Parameter(title: "Transfer") var item: String

    init() {}
    init(_ item: String) { self.item = item }

    func perform() async throws -> some IntentResult {
        let id = item
        await MainActor.run { Watcher.shared.target = id.isEmpty ? nil : id }
        return .result()
    }
}
