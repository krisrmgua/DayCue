import Foundation
import EventKit
import SwiftUI
import AppKit
import CoreGraphics

struct CalendarTint: Equatable, Hashable {
    let red: Double
    let green: Double
    let blue: Double

    var color: Color {
        Color(red: red, green: green, blue: blue)
    }

    /// `#RRGGBB` for UserDefaults.
    var hex: String {
        let r = Int((red * 255).rounded())
        let g = Int((green * 255).rounded())
        let b = Int((blue * 255).rounded())
        return String(format: "#%02X%02X%02X", min(255, max(0, r)), min(255, max(0, g)), min(255, max(0, b)))
    }

    static let fallback = CalendarTint(red: 0.55, green: 0.55, blue: 0.58)

    init(red: Double, green: Double, blue: Double) {
        self.red = min(1, max(0, red))
        self.green = min(1, max(0, green))
        self.blue = min(1, max(0, blue))
    }

    init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let value = UInt32(s, radix: 16) else { return nil }
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }

    init(color: Color) {
        let ns = NSColor(color)
        if let rgb = ns.usingColorSpace(.sRGB) {
            self.init(red: Double(rgb.redComponent), green: Double(rgb.greenComponent), blue: Double(rgb.blueComponent))
        } else {
            self = .fallback
        }
    }

    static func from(cgColor: CGColor?, calendarID: String) -> CalendarTint {
        if let cgColor, let tint = Self.fromComponents(cgColor) {
            return tint
        }
        return Self.hashed(from: calendarID)
    }

    /// EventKit / hashed default, then optional Preferences override.
    static func resolved(calendarID: String, cgColor: CGColor?) -> CalendarTint {
        let system = from(cgColor: cgColor, calendarID: calendarID)
        return Prefs.resolvedCalendarTint(id: calendarID, system: system)
    }

    private static func fromComponents(_ cg: CGColor) -> CalendarTint? {
        guard let comps = cg.components, !comps.isEmpty else { return nil }
        if comps.count >= 3 {
            return CalendarTint(red: Double(comps[0]), green: Double(comps[1]), blue: Double(comps[2]))
        }
        // Grayscale
        let g = Double(comps[0])
        return CalendarTint(red: g, green: g, blue: g)
    }

    /// Stable distinct color when EventKit has no color.
    private static func hashed(from id: String) -> CalendarTint {
        let palette: [CalendarTint] = [
            CalendarTint(red: 0.95, green: 0.35, blue: 0.35),
            CalendarTint(red: 0.95, green: 0.55, blue: 0.15),
            CalendarTint(red: 0.95, green: 0.80, blue: 0.15),
            CalendarTint(red: 0.35, green: 0.75, blue: 0.35),
            CalendarTint(red: 0.20, green: 0.70, blue: 0.85),
            CalendarTint(red: 0.40, green: 0.45, blue: 0.95),
            CalendarTint(red: 0.70, green: 0.35, blue: 0.90),
            CalendarTint(red: 0.90, green: 0.40, blue: 0.65)
        ]
        var hash: UInt64 = 5381
        for byte in id.utf8 {
            hash = ((hash << 5) &+ hash) &+ UInt64(byte)
        }
        return palette[Int(hash % UInt64(palette.count))]
    }
}

struct DayCueCalendar: Identifiable, Equatable {
    let id: String
    let name: String
    /// Color from Calendar.app / EventKit (before Preferences override).
    let systemTint: CalendarTint
    /// Effective fill color (override if set).
    let tint: CalendarTint
}

struct Meeting: Identifiable, Equatable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let calendarID: String
    let calendarName: String
    let calendarTint: CalendarTint
    /// Zoom / Meet / other join URL scraped from the event (Start preferred over Join for Zoom).
    let joinURL: URL?
    let isAllDay: Bool
    /// Event location (room / address / dial-in blurb), if set.
    let location: String?
    /// Plain-text notes / description from Calendar.
    let notes: String?

    /// Back-compat alias used by older call sites.
    var zoomURL: URL? { joinURL }

    var isZoomMeeting: Bool {
        guard let joinURL else { return false }
        return JoinLinkFinder.isZoomURL(joinURL)
    }

    var isHappening: Bool {
        let now = Date()
        return start <= now && end > now
    }

    var isUpcoming: Bool {
        start > Date()
    }

    var isPast: Bool {
        end <= Date()
    }

    var startTimeLabel: String {
        if isAllDay { return "All day" }
        let f = DateFormatter()
        f.timeStyle = .short
        f.dateStyle = .none
        return f.string(from: start)
    }

    var timeRangeLabel: String {
        if isAllDay { return "All day" }
        let f = DateFormatter()
        f.timeStyle = .short
        f.dateStyle = .none
        return "\(f.string(from: start)) – \(f.string(from: end))"
    }

    /// URL to open when the user clicks — Zoom hosts need Start, not Join.
    var openURL: URL? {
        guard let joinURL else { return nil }
        return JoinLinkFinder.openableURL(from: joinURL)
    }

    static func from(_ event: EKEvent) -> Meeting {
        let calID = event.calendar?.calendarIdentifier ?? "unknown"
        return Meeting(
            id: event.eventIdentifier ?? UUID().uuidString,
            title: event.title?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? "Untitled",
            start: event.startDate,
            end: event.endDate,
            calendarID: calID,
            calendarName: event.calendar?.title ?? "Calendar",
            calendarTint: CalendarTint.resolved(calendarID: calID, cgColor: event.calendar?.cgColor),
            joinURL: JoinLinkFinder.find(
                url: event.url,
                location: event.location,
                notes: event.notes
            ),
            isAllDay: event.isAllDay,
            location: event.location?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
            notes: plainNotes(event.notes)
        )
    }

    /// Calendar notes are often HTML — flatten to readable plain text.
    private static func plainNotes(_ raw: String?) -> String? {
        guard let raw else { return nil }
        var s = raw
        let patterns: [(String, String)] = [
            (#"(?i)<br\s*/?>"#, "\n"),
            (#"(?i)</p\s*>"#, "\n\n"),
            (#"(?i)</div\s*>"#, "\n"),
            (#"(?i)<li[^>]*>"#, "• "),
            (#"(?i)</li\s*>"#, "\n"),
            (#"<[^>]+>"#, ""),
            (#"&nbsp;"#, " "),
            (#"&amp;"#, "&"),
            (#"&lt;"#, "<"),
            (#"&gt;"#, ">"),
            (#"&quot;"#, "\""),
            (#"&#39;"#, "'")
        ]
        for (pattern, replacement) in patterns {
            s = s.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }
        s = s
            .replacingOccurrences(of: "[ \\t]+\\n", with: "\n", options: .regularExpression)
            .replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return s.nilIfEmpty
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

enum JoinLinkFinder {
    private static let urlPattern: NSRegularExpression = {
        // Broad HTTP(S) URL catcher; we filter to known meeting hosts afterward.
        let raw = #"https?://[^\s<>\"'\)\]]+"#
        return try! NSRegularExpression(pattern: raw, options: .caseInsensitive)
    }()

    static func find(url: URL?, location: String?, notes: String?) -> URL? {
        var scored: [(URL, Int)] = []

        if let url, isMeetingURL(url) {
            scored.append((sanitize(url), score(url, context: "")))
        }

        let blobs = [location, notes].compactMap { $0 }.map(htmlUnescape)
        for blob in blobs {
            for candidate in allURLs(in: blob) where isMeetingURL(candidate) {
                scored.append((sanitize(candidate), score(candidate, context: blob)))
            }
        }

        return scored.max(by: { $0.1 < $1.1 })?.0
    }

    /// Best URL to hand to `NSWorkspace`. Host `/s/` + `zak=` stay as https (browser
    /// carries host auth). Plain `/j/` links become `zoommtg://…/join` — Zoom’s
    /// `/start` deep link often no-ops without a ZAK, which looked like a dead click.
    static func openableURL(from url: URL) -> URL {
        guard isZoom(url) else { return url }

        let path = url.path.lowercased()
        // Host Start web links — keep https so Zoom can authenticate the host.
        if path.contains("/s/") || (url.query?.contains("zak=") == true) {
            return url
        }

        if let deep = zoomDesktopDeepLink(from: url) {
            return deep
        }
        return url
    }

    /// https join URL to fall back to when a `zoommtg://` open fails silently.
    static func httpsFallback(from url: URL) -> URL? {
        guard isZoom(url) else { return nil }
        if url.scheme?.lowercased() == "http" || url.scheme?.lowercased() == "https" {
            return url
        }
        return nil
    }

    private static func zoomDesktopDeepLink(from url: URL) -> URL? {
        guard let conf = zoomConferenceNumber(from: url) else { return nil }

        var items = URLComponents()
        items.scheme = "zoommtg"
        items.host = "zoom.us"
        // /join works for participants and for hosts already signed into Zoom
        // (client shows Start Meeting). /start without zak often does nothing.
        items.path = "/join"
        var query: [URLQueryItem] = [
            URLQueryItem(name: "action", value: "join"),
            URLQueryItem(name: "confno", value: conf)
        ]
        if let pwd = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?
            .first(where: { $0.name.lowercased() == "pwd" })?
            .value {
            query.append(URLQueryItem(name: "pwd", value: pwd))
        }
        items.queryItems = query
        return items.url
    }

    private static func zoomConferenceNumber(from url: URL) -> String? {
        let parts = url.path.split(separator: "/").map(String.init)
        // /j/123…, /s/123…, /wc/join/123…
        for part in parts.reversed() {
            if part.range(of: #"^\d{9,13}$"#, options: .regularExpression) != nil {
                return part
            }
        }
        return nil
    }

    private static func score(_ url: URL, context: String) -> Int {
        let path = url.path.lowercased()
        let query = (url.query ?? "").lowercased()
        let ctx = context.lowercased()
        var s = 0

        if isZoom(url) {
            s += 10
            // Host start links beat participant join links.
            if path.contains("/s/") { s += 100 }
            if query.contains("zak=") { s += 80 }
            if path.contains("/j/") { s += 20 }
            if path.contains("/w/") || path.contains("/my/") { s += 15 }
            if ctx.contains("start zoom") || ctx.contains("start meeting") { s += 40 }
            if ctx.contains("join zoom") { s += 5 }
        } else if (url.host ?? "").contains("meet.google") {
            s += 30
        } else {
            s += 25
        }
        return s
    }

    private static func allURLs(in text: String) -> [URL] {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        var out: [URL] = []
        urlPattern.enumerateMatches(in: text, options: [], range: range) { match, _, _ in
            guard let match,
                  let swiftRange = Range(match.range, in: text) else { return }
            var s = String(text[swiftRange])
            while s.last.map({ ".,);]>\"'".contains($0) }) == true {
                s.removeLast()
            }
            if let amp = s.range(of: "&amp;") {
                s = String(s[..<amp.lowerBound])
            }
            if let url = URL(string: s) {
                out.append(url)
            }
        }
        return out
    }

    private static func isMeetingURL(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        if host == "zoom.us" || host.hasSuffix(".zoom.us") { return true }
        if host == "meet.google.com" { return true }
        if host.hasSuffix("teams.microsoft.com") { return true }
        if host.contains("webex.com") { return true }
        return false
    }

    static func isZoomURL(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return host == "zoom.us" || host.hasSuffix(".zoom.us")
    }

    private static func isZoom(_ url: URL) -> Bool { isZoomURL(url) }

    private static func htmlUnescape(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "<br>", with: "\n", options: .caseInsensitive)
            .replacingOccurrences(of: "<br/>", with: "\n", options: .caseInsensitive)
            .replacingOccurrences(of: "<br />", with: "\n", options: .caseInsensitive)
            .replacingOccurrences(of: #"href=["']([^"']+)["']"#, with: " $1 ", options: .regularExpression)
    }

    private static func sanitize(_ url: URL) -> URL {
        url
    }
}
