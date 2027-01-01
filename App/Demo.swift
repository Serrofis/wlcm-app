#if DEBUG
// Made-up transfers in the form the box sends them, for the pictures. No real ones.
import Foundation

enum Demo {
    static func state(automation: Bool) -> [String: Any] {
        let now = Date().timeIntervalSince1970 * 1000
        let soon: (Double) -> Double = { now + $0 * 60000 }
        var status: [String: Any] = [
            "pcNow": now, "v": "1.8.137", "mode": "off", "page": "today_tomorrow", "waOk": true,
            "refresh": ["on": true, "next": now + 11000] as [String: Any],
            "watch": ["ac": [["id": "a", "t": "104", "city": "Santa Cruz de Tenerife", "end": soon(42)], ["id": "b", "t": "106", "city": "Vienna", "end": soon(75)]] as [[String: Any]],
                      "rem": [["id": "c", "t": "105", "city": "Paris", "note": "Call the company back", "end": soon(18)]] as [[String: Any]]] as [String: Any],
            "tn": ["on": automation, "here": true, "set": ["mins": 30], "line": "", "until": soon(26)] as [String: Any]
        ]
        var today: [String: Any] = ["on": automation, "here": true, "set": ["mins": 30], "line": "", "until": soon(21)]
        if automation {
            if ProcessInfo.processInfo.arguments.contains("-work") {
                status["tp"] = ["skip": ["g": "g1", "t": "Porto: BC & Group", "at": now] as [String: Any], "now": ["key": "x", "sk": 1, "phase": "work", "k": "bcg", "city": "Lisbon", "n": 2, "ids": ["103", "101"], "steps": ["EM", "A/C off", "BC", "Group", "A/C on"], "step": 2, "go": "BC", "goAt": now + 150000, "secs": 160] as [String: Any],
                                "mine": [["t": "Vienna: raise 10%", "p": "wait", "s": "waits for the CRM", "ids": ["106"], "sk": "m1"]] as [[String: Any]],
                                "later": later(soon)] as [String: Any]
            } else { status["tp"] = ["later": later(soon), "stops": [["at": soon(21), "day": "today"]] as [[String: Any]]] as [String: Any] }
            today["needs"] = [["id": "103", "kind": "bcg", "label": "#w-1000103-1", "city": "Lisbon", "what": "BC & Group", "why": "The group message was not sent", "again": true]] as [[String: Any]]
        }
        today["sw"] = ["acoff": true, "acon": true, "autobcg": true, "autofinal": true, "finaldctc": true, "latebk": false, "shiftstop": true]
        today["set"] = ["mins": 30, "pace": 5, "msgs": 30]
        today["msgs"] = 4
        status["ta"] = today
        status["waVia"] = "pc"; status["waGrp"] = true; status["waPeople"] = "phone"; status["sugCity"] = true
        status["sh"] = ["s": soon(-240), "e": soon(240), "t": ["n": 20, "a": 11, "nad": 3, "c": 2, "o": 4], "done": [["BC & Group", 12, 9], ["Final BC", 6, 5], ["A/C off", 8, 6], ["Raised", 3, 0]] as [[Any]], "groups": 14, "run": ["n": 3, "ms": 5400000], "errs": 1] as [String: Any]
        let activity: [[String: Any]] = [
            ["at": soon(-26), "x": "wlcm: #w-1000106-1 (Vienna) — raised 10%", "m": "pc"],
            ["at": soon(-19), "x": "WhatsApp · #w-1000104-1 → Tenerife drivers: sent ✓", "m": "pc"],
            ["at": soon(-9), "x": "Automations · CRM: #w-1000104-1 (Santa Cruz de Tenerife) — BC and Group", "m": "pc"],
            ["at": soon(-3), "x": "Automations · CRM: #w-1000102-1 (Athens) — Final BC", "m": "pc"]
        ]
        return ["ok": true, "now": now, "state": ["at": now, "status": status, "activity": activity] as [String: Any]]
    }

    private static func later(_ soon: (Double) -> Double) -> [[String: Any]] {
        [["at": soon(8), "t": "Johannesburg: autocancel", "k": "cancel", "l": ["#w-1000102-1"]], ["at": soon(9), "t": "Tokyo: Final BC", "sk": "108", "d": "today", "k": "final"], ["at": soon(9), "t": "Seville: Final BC", "sk": "120", "d": "today", "k": "final"],
         ["at": soon(10), "t": "Madrid: A/C off", "k": "acoff"], ["at": soon(12), "t": "Tomorrow Seville: BC & Group", "k": "bcg", "sk": "201", "d": "tomorrow"], ["at": soon(14), "t": "Vienna: A/C back on", "k": "acon"], ["at": soon(15), "t": "Tomorrow Porto: Best drivers", "k": "best"]]
    }

    static func list() -> [String: Any] {
        var rows: [[String: Any]] = []
        func add(_ id: String, _ city: String, _ partner: String, _ car: String, _ minutes: Int, _ time: String, _ price: String, ac: Int? = nil, tag: [String] = ["no tag", "no-tag"], raise: [String]? = nil,
                 color: String = "", band: Int = 4, side: String = "pu", place: [String] = ["x", "Airport"], worked: Int = 0, day: String = "today", off: Int? = nil) {
            var row: [String: Any] = ["id": id, "d": day, "l": "#w-1000\(id)-1", "c": city, "p": partner, "v": car, "m": minutes, "w": "27 Dec " + time, "pr": price, "b": band, "wk": worked]
            row["tg"] = [tag]
            row["n"] = tag[1] == "no-tag" ? 1 : 0
            row["lo"] = [place]
            if !side.isEmpty { row["pd"] = [side == "pu" ? "PICKUP" : "DROP-OFF", side] }
            if partner == "Booking.com" { row["bk"] = [122, "", Date().timeIntervalSince1970 * 1000 + Double(minutes - 122) * 60000, 1, ""] as [Any] }
            if let ac { row["a"] = ac }
            if let raise { row["rz"] = [raise]; row["pk"] = color }
            if let off { row["ao"] = 1; row["ae"] = off }
            rows.append(row)
        }
        add("102", "Athens", "Booking.com", "Van", 130, "14:31", "75 • 52", ac: 8, tag: ["bc & g", "bc"], band: 2, worked: 1)
        add("101", "Rome", "Airbnb", "Sedan", 199, "15:30", "60 • 44", ac: 32, band: 3)
        add("103", "Lisbon", "Trip.com", "Sedan", 301, "16:42", "38 • 29", ac: 160, place: ["x", "Port"])
        add("104", "Santa Cruz de Tenerife", "Airbnb", "Minibus", 340, "17:21", "140 • 101.2", tag: ["bc & g", "bc"], raise: ["+5.4%", "dc-tc"], color: "#74b8f4", side: "do", worked: 2, off: 42)
        add("105", "Paris", "", "Minivan", 372, "17:53", "95 • 70", ac: 192, tag: ["best", "best"], worked: 1)
        add("106", "Vienna", "Airbnb", "Sedan", 399, "18:50", "60 • 48.4", tag: ["bc & g", "bc"], raise: ["+10%", "10"], color: "#e0b92e", worked: 1, off: 75)
        add("107", "Puerto Vallarta", "", "Sedan", 455, "13:00", "129 • 98.5", ac: 215, tag: ["sugg", "suggested"], raise: ["+21%", "20"], color: "#ffb347")
        add("108", "Tokyo", "Expedia", "Sedan", 470, "02:10", "88 • 71", ac: 230, tag: ["final bc", "final"], place: ["x", "Train / station"], worked: 1)
        // the awkward ones for the columns: long texts and empty cells
        add("109", "Palma de Mallorca", "Holiday Taxis", "Minibus", 760, "03:45", "1240 • 1101.25", ac: 725, tag: ["bc & g", "bc"], raise: ["+12.5%", "10"], color: "#e0b92e", side: "both", place: ["x", "Airport port"], worked: 1)
        add("110", "Oslo", "", "", 800, "04:25", "55", side: "", place: ["x", ""])
        add("201", "Seville", "Airbnb", "Sedan", 1500, "11:20", "52 • 40", day: "tomorrow")
        return ["ok": true, "list": ["at": Date().timeIntervalSince1970 * 1000, "rows": rows, "vol": ["v": 164, "c": 153, "l": 3, "p": 8]] as [String: Any]]
    }

    static let people: [String: Any] = [
        "seq": 1, "city": "Vienna", "kind": "Sedan", "busy": "", "why": "", "whole": true, "groups": [["k": "Sedan", "n": 2, "l": ["#w-1000106-1"]]] as [[String: Any]],
        "people": [["p": "10000001", "n": "Driver One", "c": "Sedan", "k": ["Sedan"], "w": 0, "t": 41, "m": 0, "h": 0, "s": 1], ["p": "10000002", "n": "Driver Two", "c": "Sedan", "k": ["Sedan"], "w": 0, "t": 33, "m": 0, "h": 1, "s": 0],
                   ["p": "10000003", "n": "Driver Three", "c": "Sedan, Minivan", "k": ["Sedan", "Minivan"], "w": 0, "t": 28, "m": 0, "h": 0, "s": 1], ["p": "10000004", "n": "Driver Four", "c": "Sedan", "k": ["Sedan"], "w": 0, "t": 12, "m": 0, "h": 0, "s": 0],
                   ["p": "10000005", "n": "Example Transfers", "c": "Sedan, Minivan, Minibus", "k": ["Sedan", "Minivan", "Minibus"], "w": 1, "s": 1]] as [[String: Any]]
    ]
    static let outs: [[String: Any]] = [
        ["id": "ph0000001", "to": "Driver One", "phone": "10000001", "text": "Hello, are you available for this transfer?\n\nVienna, 27 Dec 18:50, Sedan\nVienna International Airport to Hotel Example\n48.4€", "img": 0],
        ["id": "ph0000002", "to": "Driver Two", "phone": "10000002", "text": "Hello", "img": 0]
    ]
    static var overview: [String: Any] {
        let now = Date(), ms = now.timeIntervalSince1970 * 1000, format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX"); format.dateFormat = "yyyy-MM-dd"
        let day = format.string(from: now), here = Calendar.current.component(.hour, from: now)
        func ride(_ id: String, _ city: String, _ partner: String, _ hours: Int) -> [String: Any] { ["id": id, "l": "#w-1000\(id)-1", "c": city, "p": partner, "t": String(format: "%02d:15", min(23, here + hours)), "date": day, "due": ms + Double(hours) * 3_600_000 + 540_000] }
        func hours(_ open: [Int: Int], shut: [Int]) -> [String: Any] {
            ["live": ms + 1000, "days": [day: ["hours": (0..<24).map { h -> [String: Any] in ["h": h, "drv": 9, "adj": open[h] != nil ? 1 : 4, "as": 2, "un": open[h] ?? 0, "blk": shut.contains(h) ? 1 : 0] }] as [String: Any]] as [String: Any]]
        }
        let steps: [String: Any] = ["at": ms, "steps": ["em": ["by": ""], "raise": ["pct": 20, "by": ""] as [String: Any], "group": ["by": ""]] as [String: Any]]
        return [
            "at": ["list": ms], "cities": [["id": "1", "name": "Phuket"], ["id": "2", "name": "Athens"], ["id": "3", "name": "Vienna"], ["id": "4", "name": "Rome"]],
            "rows": [ride("301", "Phuket", "Booking.com", 2), ride("302", "Phuket", "Booking.com", 3), ride("303", "Phuket", "Airbnb", 3), ride("304", "Phuket", "Airbnb", 4), ride("305", "Phuket", "", 5), ride("306", "Phuket", "Booking.com", 6),
                     ride("102", "Athens", "Booking.com", 2), ride("106", "Vienna", "Airbnb", 5), ride("101", "Rome", "Airbnb", 3)],
            "tr": ["301": steps, "302": steps, "303": ["at": ms, "steps": ["em": ["by": ""]]] as [String: Any], "304": ["at": ms, "steps": [String: Any]()] as [String: Any], "305": ["at": ms, "steps": [String: Any]()] as [String: Any], "306": steps, "102": steps, "106": steps, "101": steps] as [String: Any],
            "left": ["399": ["c": "Phuket", "date": day, "day": day, "r": "nad"]], "off": ["1": Double(TimeZone.current.secondsFromGMT()) * 1000, "2": Double(TimeZone.current.secondsFromGMT()) * 1000],
            "crm": ["1": hours([here + 2: 1, here + 3: 2, here + 4: 1], shut: [3, 4, min(23, here + 6)]), "2": hours([here + 2: 1], shut: [])] as [String: Any],
            "blocks": [[String: Any]](), "em": [["city": "1", "cm": "Manager", "eff": "Colleague"]],
            "events": [["city": "1", "name": "City marathon", "from": day, "to": day, "gravity": "High", "type": "Sports", "supply": -30] as [String: Any]]
        ]
    }

    /// Made-up events in real cities, to try the globe
    static var world: [String: Any] {
        let ms = Date().timeIntervalSince1970 * 1000, format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX"); format.dateFormat = "yyyy-MM-dd"
        let today = format.string(from: Date()), tomorrow = format.string(from: Date().addingTimeInterval(86400))
        func city(_ id: String, _ name: String, _ lat: Double, _ lon: Double, _ rides: Int, _ level: String = "", checked: Bool = true, wind: Double = 6) -> [String: Any] {
            ["id": id, "n": name, "cc": "XX", "la": lat, "lo": lon, "t": [rides, rides * 4 / 5], "u": [rides / 40, 0], "lv": level, "ck": checked && rides > 0 ? ms - 7_200_000 : 0, "wx": [[today, wind, 2, 0], [tomorrow, 5, 0.4, 0]] as [[Any]]]
        }
        func event(_ i: Int, _ cities: [String], _ red: Bool, _ kind: String, _ name: String, _ what: String, _ rides: Int, _ open: Int) -> [String: Any] {
            ["i": i, "c": cities, "lv": red ? "red" : "amber", "k": kind, "n": name, "from": today, "to": today, "a": "15:00", "z": "21:00", "where": "Example Square", "what": what, "url": "https://example.com/news", "src": "Example News",
             "q": cities.map { [$0, [rides / cities.count - open, open, 15, 21], NSNull()] as [Any] }, "tr": rides, "said": i == 1 ? ms - 9_000_000 : 0]
        }
        return [
            "now": ms, "today": today, "at": ms - 20_000_000, "re": ms - 7_200_000, "day": today, "fresh": true, "busy": false, "done": 39, "of": 39, "err": "",
            "cities": [city("9001", "Rome", 41.9, 12.5, 120, "red"), city("9002", "Lisbon", 38.7, -9.1, 90, "red"), city("9003", "Cairo", 30, 31.2, 40, "red"), city("9004", "Paris", 48.9, 2.4, 160, "amber"), city("9005", "Athens", 38, 23.7, 110),
                       city("9006", "Vienna", 48.2, 16.4, 60), city("9007", "London", 51.5, -0.1, 140), city("9008", "Madrid", 40.4, -3.7, 80), city("9009", "Istanbul", 41, 29, 70, wind: 19), city("9010", "Oslo", 59.9, 10.8, 12, checked: false),
                       city("9011", "Marrakech", 31.6, -8, 50), city("9012", "New York", 40.7, -74, 100, "red"), city("9013", "Tokyo", 35.7, 139.7, 60), city("9014", "Warsaw", 52.2, 21, 0), city("9015", "Prague", 50.1, 14.4, 55), city("9016", "Dubai", 25.2, 55.3, 45)],
            "ev": [event(0, ["9001"], true, "closure", "Parade closes the centre", "A made-up event: central roads are closed for a parade.", 42, 2), event(1, ["9002"], true, "strike", "Metro strike", "A made-up event: no metro all afternoon, and more cars on the road.", 31, 1),
                   event(2, ["9003"], true, "airport", "One runway closed", "A made-up event: flights land later than planned.", 9, 0), event(3, ["9012"], true, "weather", "Heavy snow", "A made-up event: snow from the afternoon on.", 60, 4), event(4, ["9004"], false, "unrest", "March planned", "A made-up event: a march along the river.", 20, 0)],
            "posts": [["i": 0, "c": ["9001"], "title": "Parade closes the centre", "said": 0, "text": "Hello team!\n\n*Rome* has a made-up parade this afternoon.\n\nWe have 42 transfers in Rome today between 15:00 and 21:00, 2 still unassigned.\n\nThank you!"] as [String: Any],
                      ["i": 1, "c": ["9002"], "title": "Metro strike", "said": ms - 9_000_000, "text": "Hello team!\n\n*Lisbon* has a made-up strike.\n\nThank you!"] as [String: Any]]
        ]
    }

    static let route: [String: Any] = ["state": "ready", "a": ["lon": 16.5697, "lat": 48.1103, "how": "place"] as [String: Any], "b": ["lon": 16.3690, "lat": 48.2030, "how": "street"] as [String: Any],
                                       "line": [[16.5697, 48.1103], [16.49, 48.142], [16.43, 48.175], [16.40, 48.19], [16.3690, 48.2030]], "km": 19.4, "min": 24]

    static let hits: [[String: Any]] = [
        ["id": "106", "l": "#w-1000106-1", "c": "Vienna", "t": "18:50", "p": "Airbnb", "w": ["traveller"]], ["id": "390", "l": "#w-1000390-1", "c": "Santa Cruz de Tenerife", "t": "09:15", "p": "Booking.com", "w": ["driver", "city"]]]

    static func card(_ id: String) -> [String: Any] {
        let now = Date().timeIntervalSince1970 * 1000
        let quick: [String: Any] = ["raise": [["", "No raise"], ["10", "+10%"], ["__to__", "Raise to %…"], ["__amount__", "New driver cost…"]], "notes": [["", "No note"], ["em", "em"], ["__custom__", "Custom note…"], ["__removelast__", "Remove the last note"]], "ln": "sent to BC and Group",
                                    "msgs": ["Hello, are you available for this transfer?"], "det": "Vienna, 27 Dec 18:50, Sedan", "dc": 48.4, "pv": ["10": 48.4], "lv": 10, "sr": "10", "srOn": 1]
        let page: [String: Any] = [
            "city": "Vienna", "from": "Vienna International Airport (VIE), 1300 Schwechat", "to": "Hotel Example, Ringstrasse 1", "when": "27 Dec 18:50", "tc": 60, "dc": 48.4, "up": 10,
            "pax": 2, "bags": 3, "seats": "1 child seat", "car": "Sedan", "partner": "Airbnb",
            "notes": [["t": "em", "at": now - 9_600_000, "by": "anna.k"], ["t": "raised 10%", "at": now - 7_000_000, "by": "anna.k"], ["t": "sent to BC and Group", "at": now - 6_000_000, "by": "ahmed"]] as [[String: Any]],
            "hist": [["t": "DC 44 → 48.4", "at": now - 7_000_000, "by": "anna.k"]] as [[String: Any]]
        ]
        return ["id": id, "sub": "#w-1000106-1", "quick": quick, "d2": page]
    }
}
#endif
