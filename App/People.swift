// Suggested and Companies: who gets the message is ticked here, the PC prepares the messages, and WhatsApp on this device sends them.
import Contacts
import SwiftUI

struct Person: Identifiable, Equatable {
    var id = "", name = "", car = "" // id: the phone number, digits only
    var kinds: [String] = []
    var company = false
    var trips: Int?, more = false, hailing = false
    var saved: Bool? // in the contacts; nil: not known
    var told: Date?

    init(_ d: [String: Any]) {
        id = text(d["p"]); name = text(d["n"]); car = text(d["c"])
        kinds = (d["k"] as? [Any] ?? []).map { text($0) }
        company = number(d["w"]) == 1
        trips = number(d["t"]).map(Int.init); more = number(d["m"]) == 1; hailing = number(d["h"]) == 1
        saved = number(d["s"]).map { $0 == 1 }
        told = number(d["a"]).flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0 / 1000) : nil }
    }
    func fits(_ kind: String) -> Bool { kind.isEmpty || kinds.isEmpty || kinds.contains(kind) }
    var words: String {
        var out = [car]
        if let trips { out.append("\(trips)\(more ? "+" : "") in 30 days") }
        if hailing { out.append("Hailing") }
        if let told { out.append("messaged \(max(1, Int(Date().timeIntervalSince(told) / 60))) min ago") }
        if let saved { out.append(saved ? "in contacts" : "not in contacts") }
        return out.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// The city's drivers and companies, as the PC sends them
struct People {
    struct Group { var kind = "", labels: [String] = []; var count = 0 }
    var seq = 0.0, city = "", kind = "", busy = "", why = "", error = ""
    var whole = false // one message with all open transfers of the city that day
    var list: [Person] = [], groups: [Group] = []

    init(_ d: [String: Any]) {
        seq = number(d["seq"]) ?? 0
        city = text(d["city"]); kind = text(d["kind"]); busy = text(d["busy"]); why = text(d["why"]); error = text(d["error"])
        whole = (d["whole"] as? NSNumber)?.boolValue ?? false
        list = (d["people"] as? [[String: Any]] ?? []).map { Person($0) }.filter { !$0.id.isEmpty }
        groups = (d["groups"] as? [[String: Any]] ?? []).map { Group(kind: text($0["k"]), labels: ($0["l"] as? [Any] ?? []).map { text($0) }, count: Int(number($0["n"]) ?? 0)) }
    }
    /// The transfers need different cars
    var mixed: Bool { groups.filter { !$0.kind.isEmpty }.count > 1 }
}

struct PeopleView: View {
    let id: String
    @State var companies: Bool
    var back: () -> Void
    var done: () -> Void
    @EnvironmentObject private var w: Watcher
    @State private var people: People?
    @State private var ticked = Set<String>()
    @State private var car: String?
    @State private var everyone = false // different cars: everybody gets all transfers
    @State private var book = false     // the box saves new people in the contacts by itself
    @State private var problem: String?
    @State private var ask: (add: Bool, send: Bool)?
    @State private var busy = false

    private var shown: [Person] { (people?.list ?? []).filter { $0.company == companies && $0.fits(car ?? "") } }
    private var picked: [Person] { (people?.list ?? []).filter { ticked.contains($0.id) } }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                Picker("", selection: $companies) { Text("Suggested").tag(false); Text("Companies").tag(true) }.pickerStyle(.segmented)
                HStack {
                    Picker("Car", selection: Binding(get: { car ?? "" }, set: { car = $0 })) {
                        Text("All cars").tag("")
                        ForEach(["Sedan", "Minivan", "Minibus"], id: \.self) { Text($0).tag($0) }
                    }
                    Spacer()
                    Button("Tick top 10") { ticked.formUnion(shown.prefix(10).map(\.id)) }.disabled(shown.isEmpty)
                    if !ticked.isEmpty { Button("Clear") { ticked = [] }.padding(.leading, 10) }
                }
                Text(status).font(.footnote).foregroundStyle(problem == nil && people?.error.isEmpty != false ? Color.soft : .warm)
                ForEach(shown) { line($0) }
                if let people, people.busy.isEmpty, people.error.isEmpty, shown.isEmpty { Text(companies ? "No company with this car." : "No driver with this car.").foregroundStyle(Color.soft) }
            }
            .padding(14)
        }
        .background(Color.ground)
        .navigationTitle(people?.city.isEmpty == false ? people!.city : w.row(id)?.city ?? "People").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarLeading) { Button("Back", systemImage: "chevron.left", action: back) } }
        .safeAreaInset(edge: .bottom) { buttons }
        .confirmationDialog(ask.map { "\(name($0)) — \(picked.count)?" } ?? "", isPresented: Binding(get: { ask != nil }, set: { if !$0 { ask = nil } }), titleVisibility: .visible) {
            if let ask { Button(name(ask)) { go(ask.add, ask.send) } }
        } message: { Text(ask.map { lines($0.add, $0.send).joined(separator: "\n") } ?? "") }
        .task { await read() }
    }

    private func line(_ p: Person) -> some View {
        let on = ticked.contains(p.id)
        return Button { if on { ticked.remove(p.id) } else { ticked.insert(p.id) } } label: {
            HStack(spacing: 12) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 21)).foregroundStyle(on ? Color.mint2 : .soft)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.name).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                    Text(p.words).font(.system(size: 12.5)).foregroundStyle(Color.soft).lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(on ? Color.raised : .panel, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(on ? Color.mint2.opacity(0.5) : .edge)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    private var status: String {
        if let problem { return problem }
        guard let people else { return "Reading the list from the PC…" }
        if !people.error.isEmpty { return people.error }
        return [ticked.isEmpty ? "Most active first" : "\(ticked.count) ticked", people.busy, people.why].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var buttons: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let people, people.mixed {
                Text("Different cars: " + people.groups.map { "\($0.count) \($0.kind.isEmpty ? "car not known" : $0.kind)" }.joined(separator: ", ")).font(.footnote.bold())
                Picker("", selection: $everyone) { Text("Split by car").tag(false); Text("Everyone gets all").tag(true) }.pickerStyle(.segmented)
            }
            HStack {
                Button("Add to contacts") { ask = (true, false) }.buttonStyle(Key())
                Button("Send") { ask = (false, true) }.buttonStyle(Key())
                Button("Add and send") { ask = (true, true) }.buttonStyle(Key(fill: .mint2, ink: .black))
            }
            .disabled(ticked.isEmpty || busy).opacity(ticked.isEmpty || busy ? 0.45 : 1)
        }
        .padding(12).background(.bar)
    }

    private func name(_ one: (add: Bool, send: Bool)) -> String { one.add ? one.send ? "Add and send" : "Add to contacts" : "Send" }

    private func lines(_ add: Bool, _ send: Bool) -> [String] {
        guard let people else { return [] }
        let new = picked.filter { $0.saved != true }
        var out: [String] = []
        if send {
            if people.mixed {
                if everyone { out.append("Different cars: everyone ticked gets all the transfers.") } else {
                    for g in people.groups { let n = picked.filter { $0.fits(g.kind) }.count; out.append("\(g.kind.isEmpty ? "Car not known" : g.kind): " + (n > 0 ? "goes to \(n)" : "nobody ticked yet")) }
                }
            }
            out.append((people.whole ? "One message per person with all open \(people.city) transfers of that day." : "One message per person.") + " You press send in WhatsApp.")
        }
        if add || (book && !new.isEmpty) { out.append(new.isEmpty ? "All of them are in your contacts already." : "\(new.count) will be added to your contacts.") }
        if send, !new.isEmpty { out.append("Messaging many new people from a new WhatsApp number can get it banned: send to a few at a time.") }
        return out
    }

    private func go(_ add: Bool, _ send: Bool) {
        busy = true
        Task {
            let failed = await w.pick(id, picked.map(\.id), add: add, send: send, all: everyone)
            busy = false
            if let failed { problem = "Not sent to the PC: \(failed)" } else { done() }
        }
    }

    private func read() async {
        guard people == nil else { return }
        #if DEBUG
        if w.demoing { take(People(Demo.people)); ticked = Set(shown.prefix(2).map(\.id)); return }
        #endif
        do {
            let asked = number(try await Relay.call("/api/command", ["type": "pick", "op": "list", "items": [id]])["now"]) ?? 0, began = Date()
            while !Task.isCancelled, Date().timeIntervalSince(began) < 900 {
                try await Task.sleep(for: .seconds(1.5))
                if people == nil, Date().timeIntervalSince(began) > 45 { problem = "The PC did not answer in 45 s."; return }
                guard let got = try? await Relay.call("/api/pick") else { continue }
                book = (got["book"] as? NSNumber)?.boolValue ?? false
                guard let pick = got["pick"] as? [String: Any], (number(pick["at"]) ?? 0) >= asked, let x = pick["x"] as? [String: Any], text(x["key"]) == id else { continue }
                let new = People(x)
                if new.seq != people?.seq { take(new) }
                if new.busy.isEmpty { return }
            }
        } catch is CancellationError {} catch { problem = "Could not read it: \(error.localizedDescription)" }
    }
    private func take(_ new: People) {
        if car == nil { car = ["Sedan", "Minivan", "Minibus"].contains(new.kind) ? new.kind : "" }
        people = new
    }
}

// MARK: what waits to be sent from this device

struct Out: Identifiable, Equatable {
    struct Contact: Equatable { var first = "", last = "", phone = "" }
    var id = "", to = "", phone = "", code = "", text = "", why = ""
    var picture = false
    var contacts: [Contact] = []

    init(_ d: [String: Any]) {
        id = wlcm(d["id"]); to = wlcm(d["to"]); phone = wlcm(d["phone"]); code = wlcm(d["code"]); text = wlcm(d["text"]); why = wlcm(d["why"])
        picture = number(d["img"]) == 1
        contacts = (d["ct"] as? [[String: Any]] ?? []).map { Contact(first: wlcm($0["f"]), last: wlcm($0["l"]), phone: wlcm($0["p"])) }
    }
}
/// `text` under another name, for a type that has a field called text
private func wlcm(_ value: Any?) -> String { text(value) }

struct OutBar: View {
    var open: () -> Void
    @EnvironmentObject private var w: Watcher
    var body: some View {
        if let one = w.outs.first {
            Button(action: open) {
                HStack {
                    Image(systemName: one.contacts.isEmpty ? "paperplane.fill" : "person.crop.circle.badge.plus")
                    Text(w.outs.count > 1 ? "\(w.outs.count) WhatsApp messages to send" : one.contacts.isEmpty ? "WhatsApp to send: \(one.to)" : "Contacts to add: \(one.contacts.count)").lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.right").font(.footnote.bold())
                }
                .font(.system(size: 15, weight: .bold)).foregroundStyle(.black).padding(.horizontal, 14).frame(minHeight: 46)
                .background(Color(hex: 0x57E08A), in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
        }
    }
}

/// One message at a time: open it in WhatsApp, send it there, come back and press Sent. The PC writes the note then.
struct OutView: View {
    @EnvironmentObject private var w: Watcher
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var picture: URL?
    @State private var busy = false
    @State private var error: String?
    @State private var said: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let one = w.outs.first { message(one) } else { Text("Nothing more to send.").foregroundStyle(Color.soft) }
                    if let error { Text(error).foregroundStyle(Color.warm) }
                }
                .padding(14).frame(maxWidth: 620, alignment: .leading).frame(maxWidth: .infinity)
            }
            .background(Color.ground)
            .navigationTitle(w.outs.count > 1 ? "1 of \(w.outs.count)" : "WhatsApp").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Later") { dismiss() } }
        }
        .preferredColorScheme(.dark)
        .task(id: w.outs.first?.id) {
            picture = nil; error = nil; said = nil
            guard let one = w.outs.first, one.picture else { return }
            do { picture = try await w.picture(one.id) } catch is CancellationError {} catch { self.error = "The picture did not load: \(error.localizedDescription)" }
        }
    }

    @ViewBuilder private func message(_ one: Out) -> some View {
        let opened = w.outOpened.contains(one.id)
        Text(one.to).font(.system(size: 22, weight: .bold))
        if one.contacts.isEmpty {
            Text(one.phone.isEmpty ? "WhatsApp group" : "+" + one.phone).font(.footnote).foregroundStyle(Color.soft)
            if !one.why.isEmpty { Text(one.why + ". Look in the chat first: it may be there already.").font(.footnote).foregroundStyle(Color.amber) }
            if one.picture {
                if let picture, let image = UIImage(contentsOfFile: picture.path) { Image(uiImage: image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 10)) } else if error == nil { ProgressView("Loading the picture…") }
            }
            if !one.text.isEmpty { Text(one.text).font(.system(size: 14)).textSelection(.enabled).padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Color.panel, in: RoundedRectangle(cornerRadius: 12)) }
            if one.picture {
                if let picture {
                    ShareLink(item: picture) { Text("Share the picture to WhatsApp") }.buttonStyle(Key(fill: .mint2, ink: .black))
                        .simultaneousGesture(TapGesture().onEnded { copy(one); w.outOpened.insert(one.id) })
                    Text("The text is copied: paste it as the caption.").font(.footnote).foregroundStyle(Color.soft)
                }
            } else if !one.phone.isEmpty { open("Open in WhatsApp", "https://wa.me/\(one.phone)?text=\(filled(one.text))", one) } else {
                if !one.code.isEmpty { open("Copy the text and open the group", "https://chat.whatsapp.com/\(one.code)", one, copying: true) }
                open(one.code.isEmpty ? "Pick the chat, text filled in" : "Or pick the chat, text filled in", "https://wa.me/?text=\(filled(one.text))", one, main: one.code.isEmpty)
            }
        } else {
            Text("They go into this device’s contacts, and WhatsApp finds them there.").font(.footnote).foregroundStyle(Color.soft)
            Panel { ForEach(Array(one.contacts.enumerated()), id: \.offset) { Text(($0.element.first + " " + $0.element.last).trimmingCharacters(in: .whitespaces)).font(.system(size: 15)) } }
            Button(one.contacts.count == 1 ? "Add this contact" : "Add all \(one.contacts.count)") { add(one) }.buttonStyle(Key(fill: .mint2, ink: .black)).disabled(busy)
        }
        if let said { Text(said).font(.footnote).foregroundStyle(Color.mint2) }
        HStack {
            Button(one.contacts.isEmpty ? "Sent" : "Added") { answer(one, true) }.buttonStyle(Key(fill: Color(hex: 0x6FD16F), ink: .black)).disabled(!opened || busy).opacity(opened ? 1 : 0.4)
            Button(one.contacts.isEmpty ? "Not sent" : "Not added") { answer(one, false) }.buttonStyle(Key()).disabled(busy)
        }
        .padding(.top, 4)
    }

    private func filled(_ words: String) -> String { words.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")) ?? "" }
    private func copy(_ one: Out) { UIPasteboard.general.string = one.text }
    private func open(_ label: String, _ link: String, _ one: Out, copying: Bool = false, main: Bool = true) -> some View {
        Button(label) {
            if copying { copy(one) }
            guard let url = URL(string: link) else { return }
            openURL(url) { ok in if ok { w.outOpened.insert(one.id) } else { error = "WhatsApp did not open." } }
        }
        .buttonStyle(main ? Key(fill: .mint2, ink: .black) : Key())
    }

    private func answer(_ one: Out, _ sent: Bool) {
        busy = true
        Task {
            error = await w.outAnswer(one, sent)
            busy = false
            if w.outs.isEmpty { dismiss() }
        }
    }

    private func add(_ one: Out) {
        busy = true
        Task {
            do {
                let new = try await Book.add(one.contacts)
                w.outOpened.insert(one.id)
                said = new == one.contacts.count ? "Added \(new)." : "Added \(new), the other \(one.contacts.count - new) were there already."
            } catch { self.error = "Not added: \(error.localizedDescription)" }
            busy = false
        }
    }
}

enum Book {
    /// Whoever is there already, by phone number, is left alone. Returns how many were new.
    static func add(_ people: [Out.Contact]) async throws -> Int {
        let store = CNContactStore()
        guard try await store.requestAccess(for: .contacts) else { throw RelayError(text: "wlcm may not use the contacts. Allow it in Settings.") }
        return try await Task.detached {
            let save = CNSaveRequest()
            var new = 0
            for one in people {
                let number = CNPhoneNumber(stringValue: "+" + one.phone)
                let there = try store.unifiedContacts(matching: CNContact.predicateForContacts(matching: number), keysToFetch: [CNContactIdentifierKey as CNKeyDescriptor])
                guard there.isEmpty else { continue }
                let contact = CNMutableContact()
                contact.givenName = one.first
                contact.familyName = one.last
                contact.phoneNumbers = [CNLabeledValue(label: CNLabelPhoneNumberMobile, value: number)]
                save.add(contact, toContainerWithIdentifier: nil)
                new += 1
            }
            if new > 0 { try store.execute(save) }
            return new
        }.value
    }
}
