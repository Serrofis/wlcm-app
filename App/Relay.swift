// The box: the same addresses the current app uses. Nothing was changed there for this app.
import Foundation
import Security
import SwiftUI

struct RelayError: LocalizedError {
    var text: String
    var unpaired = false
    var errorDescription: String? { text }
}

enum Relay {
    static let base = URL(string: "https://wlcm.eserris.com")!

    @discardableResult
    static func call(_ path: String, _ body: [String: Any]? = nil) async throws -> [String: Any] {
        var request = URLRequest(url: URL(string: path, relativeTo: base)!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        if let token = Keychain.token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let data: Data, response: URLResponse
        do { (data, response) = try await URLSession.shared.data(for: request, delegate: Meter.shared) } catch {
            // it may have arrived although no answer came back: never invite a second press blindly
            let why = (error as? URLError)?.code
            let unsure = body != nil && (why == .timedOut || why == .networkConnectionLost)
            throw RelayError(text: unsure ? "The box did not answer, so it may have gone through. Look at the transfer before you press again." : "No connection to the box")
        }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 { throw RelayError(text: "This device is not paired", unpaired: true) }
        guard let out = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw RelayError(text: "The box answered \(code)") }
        guard out["ok"] as? Bool == true else { throw RelayError(text: out["error"] as? String ?? "The box said no (\(code))") }
        return out
    }

    /// A button of the CRM on one transfer, as the current app's Quickbar sends it.
    static func send(_ action: String, _ item: String, raise: String = "", note: String = "", custom: String = "") async throws {
        if let part = Act.part(action) { // an answer to something the automation left for you: did / retry
            try await call("/api/command", ["type": "set", "item": "ta", "key": part.key, "id": item, "kind": part.kind])
            return
        }
        switch action {
        case "stop": try await call("/api/command", ["type": "today", "value": "stop"])
        case "wake": try await call("/api/command", ["type": "wake"])
        case "nad": try await call("/api/command", ["type": "quick", "item": item, "action": "nad"])
        case "ac": try await call("/api/command", ["type": "bulk", "items": [item], "action": "ac"]) // it flips: only for one that is off
        case "acon": try await call("/api/command", ["type": "quick", "item": item, "action": "acon"])
        case "acoff": try await call("/api/command", ["type": "quick", "item": item, "action": "acoff"])
        default: try await call("/api/command", ["type": "bulk", "items": [item], "action": action, "raise": raise, "note": note, "custom": custom])
        }
    }
}

/// How much data the app used, as it came over the air.
final class Meter: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    static let shared = Meter()
    private let lock = NSLock()
    private var sum: Int64 = 0
    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        lock.lock(); defer { lock.unlock() }
        for one in metrics.transactionMetrics {
            sum += one.countOfResponseBodyBytesReceived + one.countOfResponseHeaderBytesReceived + one.countOfRequestHeaderBytesSent + one.countOfRequestBodyBytesSent
        }
    }
    func take() -> Int64 { lock.lock(); defer { lock.unlock() }; let out = sum; sum = 0; return out }
}

/// The pairing token. Readable while the phone is locked, so the checks go on; never leaves this device.
enum Keychain {
    private static let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "wlcm", kSecAttrAccount as String: "pairing"]

    static var token: String? {
        get {
            var ask = query
            ask[kSecReturnData as String] = true
            var out: CFTypeRef?
            guard SecItemCopyMatching(ask as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
            return String(data: data, encoding: .utf8)
        }
        set {
            SecItemDelete(query as CFDictionary)
            guard let newValue else { return }
            var add = query
            add[kSecValueData as String] = Data(newValue.utf8)
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(add as CFDictionary, nil)
        }
    }
}

func text(_ value: Any?) -> String {
    if let value = value as? String { return value }
    if let value = value as? NSNumber { return value.stringValue }
    return ""
}
func number(_ value: Any?) -> Double? { (value as? NSNumber)?.doubleValue ?? Double(value as? String ?? "") }

struct Tag: Equatable { var text: String; var type: String }

extension Color {
    /// "#74b8f4" or "rgb(116, 184, 244)", as the PC sends the driver cost's colour
    init?(css: String) {
        if css.hasPrefix("#"), css.count == 7, let hex = UInt32(css.dropFirst(), radix: 16) { self.init(hex: hex); return }
        let parts = css.split(whereSeparator: { !$0.isNumber && $0 != "." }).compactMap { Double($0) }
        guard css.hasPrefix("rgb"), parts.count >= 3 else { return nil }
        self.init(red: parts[0] / 255, green: parts[1] / 255, blue: parts[2] / 255)
    }
}

struct Row: Identifiable, Equatable {
    var id = "", day = "", city = "", label = "", partner = "", car = "", time = "", price = ""
    var tags: [String] = []
    var noTag = false, acOff = false
    var band = 4
    var pickup: Date?, ac: Date?
    // the columns of the current app's list
    var chips: [Tag] = [], raises: [Tag] = []
    var tc = "", dc = "", dcColor: Color?
    var side = "", places: [String] = [], placeNames = "" // P, D or P+D; symbols; "airport port"
    var worked = 0        // 1 you, 2 only wlcm
    var acBack: Date?     // A/C off: when its time is over
    var late: Late?       // Booking.com: cancelled by itself, yes or no

    /// at: when the PC read the list; skew: this device's clock minus the box's (both in ms)
    init?(_ d: [String: Any], at: Double, skew: Double) {
        id = text(d["id"])
        guard !id.isEmpty else { return nil }
        day = text(d["d"]); city = text(d["c"]); label = text(d["l"]); car = text(d["v"])
        let p = text(d["p"]).trimmingCharacters(in: .whitespaces), low = p.lowercased()
        partner = low.hasPrefix("booking") ? "Booking.com" : low.hasPrefix("trip") ? "Trip" : p
        price = text(d["pr"]).replacingOccurrences(of: " • ", with: " · ")
        let w = text(d["w"])
        time = w.range(of: #"\b\d{1,2}:\d{2}\b"#, options: .regularExpression).map { String(w[$0]) } ?? w
        let pairs = (d["tg"] as? [[Any]] ?? []).map { (text($0.first), $0.count > 1 ? text($0[1]) : "") }
        tags = pairs.filter { $0.1 != "no-tag" }.map(\.0) + (d["rz"] as? [[Any]] ?? []).map { text($0.first) }
        noTag = number(d["n"]) == 1 || pairs.contains { $0.1 == "no-tag" }
        acOff = number(d["ao"]) == 1
        band = Int(number(d["b"]) ?? 4)
        let date: (Any?) -> Date? = { value in number(value).map { Date(timeIntervalSince1970: (at + $0 * 60000 + skew) / 1000) } }
        pickup = date(d["m"])
        ac = acOff ? nil : date(d["a"])
        chips = pairs.map { Tag(text: $0.0, type: $0.1) }
        raises = (d["rz"] as? [[Any]] ?? []).map { Tag(text: text($0.first), type: $0.count > 1 ? text($0[1]) : "") }
        let money = text(d["pr"]).components(separatedBy: "•").map { $0.trimmingCharacters(in: .whitespaces) }
        tc = money.first ?? ""
        dc = money.count > 1 ? money[1] : ""
        dcColor = Color(css: text(d["pk"]))
        let sides = d["pd"] as? [Any] ?? []
        if sides.count > 1 { side = ["pu": "P", "do": "D"][text(sides[1])] ?? "P+D" }
        let marks = d["lo"] as? [[Any]] ?? []
        placeNames = marks.map { $0.count > 1 ? text($0[1]).lowercased() : "" }.joined(separator: " ")
        if placeNames.contains("airport") { places.append("airplane") }
        if marks.contains(where: { text($0.count > 1 ? $0[1] : nil).lowercased().hasPrefix("port") }) { places.append("ferry") }
        if placeNames.contains("train") { places.append("tram") }
        if let bk = d["bk"] as? [Any], !bk.isEmpty {
            let part: (Int) -> Any? = { bk.indices.contains($0) ? bk[$0] : nil }
            var one = Late(minutes: Int(number(part(0)) ?? 122), state: text(part(1)), why: text(part(4)), can: (part(3) as? NSNumber)?.boolValue ?? false)
            if let due = number(part(2)), due > 0 { one.at = Date(timeIntervalSince1970: (due / 60000).rounded() * 60) } else { one.at = pickup?.addingTimeInterval(-Double(one.minutes) * 60) }
            late = one
        }
        worked = Int(number(d["wk"]) ?? 0)
        acBack = acOff ? (date(d["ae"]) ?? date(d["a"])) : nil
    }
    init() {}
}
