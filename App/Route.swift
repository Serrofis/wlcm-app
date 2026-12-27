// The map on a transfer's page. The box finds the two places and the road route, as in the current app; Apple's map draws them.
import MapKit
import SwiftUI

struct Route: Equatable {
    var state = "", why = ""
    var from: CLLocationCoordinate2D?, to: CLLocationCoordinate2D?
    var fromHow = "", toHow = ""
    var line: [CLLocationCoordinate2D] = []
    var km: Double?, minutes: Double?

    init(_ d: [String: Any]) {
        let point: (Any?) -> CLLocationCoordinate2D? = { value in
            guard let p = value as? [String: Any], let lat = number(p["lat"]), let lon = number(p["lon"]) else { return nil }
            return CLLocationCoordinate2D(latitude: lat, longitude: lon)
        }
        state = text(d["state"]); why = text(d["why"])
        from = point(d["a"]); to = point(d["b"])
        fromHow = text((d["a"] as? [String: Any])?["how"]); toHow = text((d["b"] as? [String: Any])?["how"])
        line = (d["line"] as? [[Any]] ?? []).compactMap { p in
            guard p.count > 1, let lon = number(p[0]), let lat = number(p[1]) else { return nil }
            return CLLocationCoordinate2D(latitude: lat, longitude: lon)
        }
        km = number(d["km"]); minutes = number(d["min"])
    }
    static func == (a: Route, b: Route) -> Bool { a.state == b.state && a.why == b.why && a.line.count == b.line.count && a.from?.latitude == b.from?.latitude && a.to?.latitude == b.to?.latitude }

    var words: String {
        let how = ["street": "by the street", "place": "by the place name", "area": "by the area only"]
        var out: [String] = []
        if let km, let minutes { let m = Int(minutes); out.append("\(km.formatted()) km, about " + (m < 60 ? "\(m) min" : "\(m / 60) h \(m % 60) min") + " drive") }
        if let word = how[fromHow] { out.append("pickup " + word) }
        if let word = how[toHow] { out.append("drop-off " + word) }
        if !why.isEmpty { out.append(why) }
        return out.joined(separator: " · ")
    }
}

struct RouteMap: View {
    let from: String, to: String, city: String
    @EnvironmentObject private var w: Watcher
    @State private var route: Route?
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Group {
                if let route, route.from != nil || route.to != nil {
                    Map(interactionModes: [.pan, .zoom]) {
                        if route.line.count > 1 { MapPolyline(coordinates: route.line).stroke(Color.mint2, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round)) }
                        if let from = route.from { Marker("Pickup", systemImage: "figure.wave", coordinate: from).tint(Color(hex: 0x2FBF71)) }
                        if let to = route.to { Marker("Drop-off", systemImage: "flag.checkered", coordinate: to).tint(Color(hex: 0x4AA8FF)) }
                    }
                    .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
                } else {
                    Color.ground.overlay { Text(problem ?? "Finding the places on the map…").font(.footnote).foregroundStyle(Color.soft).multilineTextAlignment(.center).padding() }
                }
            }
            .frame(height: 230).clipShape(RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.edge))
            if let words = route?.words, !words.isEmpty { Text(words).font(.system(size: 12)).foregroundStyle(Color.soft) }
        }
        .task(id: from + to) { await find() }
    }

    private func find() async {
        for _ in 0..<11 {
            do {
                let got = try await w.route(from, to, city)
                if got.state == "working" { try await Task.sleep(for: .seconds(1.5)); continue }
                if got.state == "failed" || (got.from == nil && got.to == nil) { problem = got.why.isEmpty ? "The places could not be found." : got.why } else { route = got }
                return
            } catch is CancellationError { return } catch { problem = "The map could not be loaded."; return }
        }
        problem = "The map services are slow right now."
    }
}
