// How the widgets look, and what they know. Shared with the app, which draws them for the pictures.
import SwiftUI
import WidgetKit

struct HomeEntry: TimelineEntry {
    struct Item: Hashable { var id = "", city = "", what = ""; var end: Date? }
    enum State { case ready, setup, failed(String) }
    var date = Date()
    var state = State.ready
    var items: [Item] = []
    var open = 0, untagged = 0
    var all: Int?, covered: Int?
    var pcOn = true
    var automation = false

    static let sample = HomeEntry(items: [Item(id: "1", city: "Athens", what: "A/C", end: Date().addingTimeInterval(480)), Item(id: "2", city: "Rome", what: "No tag yet"), Item(id: "3", city: "Lisbon", what: "No tag yet")],
                                  open: 8, untagged: 2, all: 164, covered: 153)
}

struct HomeFace: View {
    let e: HomeEntry
    let family: WidgetFamily

    private var problem: String? {
        switch e.state {
        case .setup: "Hold the widget, Edit Widget, and paste the key from wlcm’s settings."
        case .failed(let why): why
        case .ready: e.pcOn ? nil : "The PC is not connected"
        }
    }
    private var title: String { e.items.isEmpty ? "Nothing needs you" : e.items.count == 1 ? "1 needs you" : "\(e.items.count) need you" }

    var body: some View {
        switch family {
        case .accessoryInline: Text(problem == nil ? "wlcm: \(title)" : "wlcm: open the app")
        case .accessoryCircular:
            VStack(spacing: 0) {
                Text(problem == nil ? "\(e.items.count)" : "–").font(.system(size: 24, weight: .bold).monospacedDigit())
                Text("wlcm").font(.system(size: 10, weight: .semibold))
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text(problem ?? title).font(.system(size: 15, weight: .bold)).widgetAccentable().lineLimit(problem == nil ? 1 : 3)
                if problem == nil {
                    Text(e.items.isEmpty ? "\(e.open) unassigned" : e.items.prefix(2).map(\.city).joined(separator: ", ")).font(.system(size: 13)).lineLimit(1)
                    Text("\(e.open) open · \(e.untagged) untagged").font(.system(size: 13)).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        default: home
        }
    }

    private var home: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("wlcm").font(.system(size: 14, weight: .bold)).foregroundStyle(Color.mint2)
                if e.automation { Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.mint2) }
                Spacer(minLength: 0)
                Text(e.date, format: .dateTime.hour().minute()).font(.system(size: 11).monospacedDigit()).foregroundStyle(Color.soft)
            }
            if let problem { Text(problem).font(.system(size: 13)).foregroundStyle(Color.warm); Spacer(minLength: 0) } else {
                Text(title).font(.system(size: family == .systemSmall ? 17 : 19, weight: .bold)).foregroundStyle(e.items.isEmpty ? Color.soft : .white).lineLimit(1).minimumScaleFactor(0.7)
                ForEach(e.items.prefix(family == .systemSmall ? 2 : 3), id: \.self) { one in
                    if family == .systemSmall { line(one) } else { Link(destination: URL(string: "wlcm-app://transfer/\(one.id)")!) { line(one) } }
                }
                Spacer(minLength: 0)
                HStack(spacing: 10) {
                    count(e.open, family == .systemSmall ? "open" : "unassigned"); count(e.untagged, "untagged")
                    if family != .systemSmall { if let all = e.all { count(all, "volume") }; if let covered = e.covered { count(covered, "covered") } }
                }
            }
        }
        .foregroundStyle(.white).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    private func line(_ one: HomeEntry.Item) -> some View {
        HStack(spacing: 6) {
            Text(one.city).font(.system(size: 14, weight: .semibold)).lineLimit(1)
            Spacer(minLength: 4)
            if let end = one.end, end > e.date { Text(timerInterval: e.date...end, countsDown: true).monospacedDigit().multilineTextAlignment(.trailing).foregroundStyle(Color.warm).frame(width: 46, alignment: .trailing) } else { Text(family == .systemSmall ? "" : one.what).foregroundStyle(Color.amber).lineLimit(1) }
        }
        .font(.system(size: 13))
    }
    private func count(_ n: Int, _ name: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) { Text("\(n)").font(.system(size: 14, weight: .bold).monospacedDigit()); Text(name).font(.system(size: 11)).foregroundStyle(Color.soft) }.lineLimit(1).minimumScaleFactor(0.7)
    }
}
