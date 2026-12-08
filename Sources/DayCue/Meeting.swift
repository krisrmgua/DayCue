import Foundation
import EventKit

struct Meeting: Identifiable, Equatable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let calendarName: String
    /// Zoom / Meet / other join URL scraped from the event (Start preferred over Join for Zoom).
    let joinURL: URL?
    let isAllDay: Bool

    /// Back-compat alias used by older call sites.
    var zoomURL: URL? { joinURL }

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
        Meeting(
            id: event.eventIdentifier ?? UUID().uuidString,
            title: event.title?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? "Untitled",
            start: event.startDate,
            end: event.endDate,
            calendarName: event.calendar?.title ?? "Calendar",
            joinURL: JoinLinkFinder.find(
                url: event.url,
                location: event.location,
                notes: event.notes
            ),
            isAllDay: event.isAllDay
        )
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

    private static func isZoom(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return host == "zoom.us" || host.hasSuffix(".zoom.us")
    }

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
