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

    /// Prefer Zoom Start deep links so hosts don't hit the participant Join flow.
    static func openableURL(from url: URL) -> URL {
        guard isZoom(url) else { return url }

        let path = url.path.lowercased()
        // Already a host Start link (/s/… or zak=) — open as-is (browser → Zoom as host).
        if path.contains("/s/") || (url.query?.contains("zak=") == true) {
            return url
        }

        // Convert https://…zoom.us/j/123?pwd=… → zoommtg://zoom.us/start?confno=123&pwd=…
        // so the desktop app starts the meeting when you're the host.
        if let start = zoomStartDeepLink(from: url) {
            return start
        }
        return url
    }

    private static func zoomStartDeepLink(from url: URL) -> URL? {
        let path = url.path
        // /j/123456789 or /wc/join/123456789
        guard let conf = path.split(separator: "/").last.map(String.init),
              conf.range(of: #"^\d{9,12}$"#, options: .regularExpression) != nil else {
            return nil
        }

        var items = URLComponents()
        items.scheme = "zoommtg"
        items.host = "zoom.us"
        items.path = "/start"
        var query: [URLQueryItem] = [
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
