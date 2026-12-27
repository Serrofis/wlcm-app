// The shift card on the Lock Screen: what it shows, how it looks and what its buttons do.
// Used by the app (which updates it) and by the card's extension (which draws it).
import ActivityKit
import AppIntents
import SwiftUI

struct ShiftAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        enum Mode: String, Codable { case need, sure, sent, failed, quiet, auto, away }
        var mode: Mode
        var item = ""            // the transfer's id
        var kind = ""            // "New on Today"
        var city = ""
        var word = ""            // what the clock counts to: "A/C", "Pickup"
        var deadline: Date?
        var line = ""
        var action = ""          // bcg, acoff
        var more = 0             // how many wait after this one
        var checked = Date()
        var until: Date?         // the end of the shift, or of the automation
        var left = ""            // something the automation left for you: its kind of step
        var again = false        // and it can be tried again
    }
    var started: Date
}

enum Act {
    /// "retry:final" and "did:final": an answer to something the automation left for you
    static func part(_ action: String) -> (key: String, kind: String)? {
        let bits = action.split(separator: ":", maxSplits: 1).map(String.init)
        return bits.count == 2 && ["did", "retry"].contains(bits[0]) ? (bits[0], bits[1]) : nil
    }
    static func name(_ action: String) -> String {
        if let part = part(action) { return part.key == "did" ? "I did it" : "Try again" }
        switch action {
        case "bcg": return "BC & Group"
        case "bc": return "BC"
        case "final": return "Final BC"
        case "acoff": return "A/C off"
        case "apply": return "Apply"
        case "stop": return "Stop"
        case "acon": return "A/C back on"
        case "wake": return "Wake PC"
        case "nad": return "Cancel"
        case "ac": return "A/C on"
        default: return action
        }
    }
    static func what(_ action: String) -> String {
        if part(action)?.key == "retry" { return "The automation does this step again." }
        switch action {
        case "bcg": return "Broadcast and the city WhatsApp group message."
        case "ac", "acon": return "AutoCancel goes back on."
        case "bc": return "Broadcast, no WhatsApp group."
        case "final": return "Broadcast with A/C on, and the group message."
        case "acoff": return "It does not cancel by itself until A/C is back on."
        case "apply": return "Notes and price only, nothing is broadcast."
        default: return ""
        }
    }
    static func color(_ action: String) -> Color {
        switch action {
        case "bcg", "bc": return Color(hex: 0x4AA8FF)
        case "final": return Color(hex: 0xFF6B5E)
        case "acoff": return Color(hex: 0x6FD16F)
        default: return Color(hex: 0x8FFFD5)
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }
    static let mint2 = Color(hex: 0x8FFFD5)
    static let soft = Color(hex: 0xA1A1AA)
    static let amber = Color(hex: 0xFFB347)
    static let warm = Color(hex: 0xFF8F87)
}

/// The app puts its own function here when it starts; the buttons below call it in the app, not in the extension.
@MainActor enum CardDesk {
    static var press: (@MainActor (String, String, String) async -> Void)?
}

struct CardIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "wlcm shift card"
    static let isDiscoverable = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Press") var press: String
    @Parameter(title: "Transfer") var item: String
    @Parameter(title: "Action") var action: String

    init() {}
    init(_ press: String, item: String = "", action: String = "") {
        self.press = press
        self.item = item
        self.action = action
    }

    func perform() async throws -> some IntentResult {
        let go = await CardDesk.press
        await go?(press, item, action)
        return .result()
    }
}

struct ShiftCard: View {
    let s: ShiftAttributes.ContentState
    var stale = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(top).fontWeight(.semibold).foregroundStyle(tint)
                Spacer(minLength: 4)
                right.foregroundStyle(Color.soft)
            }
            .font(.system(size: 13)).lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title).font(.system(size: 21, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 4)
                if s.mode == .need, let end = s.deadline {
                    HStack(spacing: 4) { Text(s.word); Clock(end: end) }
                        .font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.amber).lineLimit(1).fixedSize()
                }
            }
            .padding(.top, 4)
            Text(s.line).font(.system(size: 14)).foregroundStyle(Color(hex: 0xD4D4D8)).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 8)
            HStack(spacing: 8) { buttons }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 13)
        .frame(maxWidth: .infinity, minHeight: 150, maxHeight: 160, alignment: .topLeading)
    }

    private var top: String {
        if stale { return "Not checked since \(s.checked.formatted(date: .omitted, time: .shortened))" }
        switch s.mode {
        case .need: return s.kind
        case .sure: return "Sure?"
        case .sent: return "Sent to the PC"
        case .failed: return "Not sent"
        case .quiet: return "On shift"
        case .auto: return "Automation on"
        case .away: return "The PC is not connected"
        }
    }

    private var tint: Color {
        if stale { return .warm }
        switch s.mode {
        case .sure: return Color(hex: 0xFFD27A)
        case .failed, .away: return .warm
        default: return .mint2
        }
    }

    @ViewBuilder private var right: some View {
        if stale {
            Text("Open the app")
        } else if s.mode == .need {
            Text(s.more > 0 ? "\(s.more) more after this" : "The only one")
        } else if s.mode == .auto, let end = s.until {
            Text("stops at \(end.formatted(date: .omitted, time: .shortened))")
        } else if s.mode == .quiet, let end = s.until {
            Text("until \(end.formatted(date: .omitted, time: .shortened))")
        } else {
            Text("")
        }
    }

    private var title: String {
        switch s.mode {
        case .sure, .sent, .failed: return s.city.isEmpty ? Act.name(s.action) : "\(Act.name(s.action)) for \(s.city)"
        case .away: return "No new transfers come in"
        default: return s.city
        }
    }

    @ViewBuilder private var buttons: some View {
        switch s.mode {
        case .need where !s.left.isEmpty:
            if s.again { press("Try again", "ask", action: "retry:" + s.left, fill: .mint2, ink: Color(hex: 0x04130D)) }
            press("I did it", "yes", action: "did:" + s.left)
            open("Open", s.item)
        case .need:
            press(Act.name(s.action), "ask", fill: Act.color(s.action), ink: Color(hex: 0x06121F))
            open("Quickbar", s.item)
            if s.action != "acoff" { press("10 min", "later") } // it cancels before that
        case .sure:
            press("Yes, send", "yes", fill: .mint2, ink: Color(hex: 0x04130D))
            press("Back", "back")
        case .sent, .failed:
            press("Show the next one", "next")
        case .auto:
            press("Stop", "ask")
            open("Open", "")
        case .away:
            press("Wake PC", "wake", fill: .mint2, ink: Color(hex: 0x04130D))
            open("Open", "")
        case .quiet:
            open("Open", "")
        }
    }

    private func face(_ text: String, _ fill: Color, _ ink: Color) -> some View {
        Text(text).font(.system(size: 15, weight: .bold)).lineLimit(1).minimumScaleFactor(0.75)
            .padding(.horizontal, 6).frame(maxWidth: .infinity).frame(height: 44)
            .background(fill, in: RoundedRectangle(cornerRadius: 14)).foregroundStyle(ink)
    }

    private func press(_ text: String, _ what: String, action: String? = nil, fill: Color = Color(hex: 0x2A2A2E), ink: Color = .white) -> some View {
        Button(intent: CardIntent(what, item: s.item, action: action ?? s.action)) { face(text, fill, ink) }.buttonStyle(.plain)
    }

    private func open(_ text: String, _ item: String) -> some View {
        Link(destination: URL(string: "wlcm-app://transfer/\(item)")!) { face(text, Color(hex: 0x2A2A2E), .white) }
    }
}

/// Counts down by itself, also while the app sleeps.
struct Clock: View {
    let end: Date
    var body: some View {
        let now = Date()
        if end > now {
            Text(timerInterval: now...end, countsDown: true).monospacedDigit().multilineTextAlignment(.trailing)
                .frame(width: end.timeIntervalSince(now) >= 3600 ? 66 : 48, alignment: .trailing)
        } else {
            Text("now")
        }
    }
}
