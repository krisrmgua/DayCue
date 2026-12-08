import Foundation
import EventKit

struct Meeting: Identifiable, Equatable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let calendarName: String
    let zoomURL: URL?
    let isAllDay: Bool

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

    static func from(_ event: EKEvent) -> Meeting {
        Meeting(
            id: event.eventIdentifier ?? UUID().uuidString,
            title: event.title?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? "Untitled",
            start: event.startDate,
            end: event.endDate,
            calendarName: event.calendar?.title ?? "Calendar",
            zoomURL: ZoomLinkFinder.find(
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

enum ZoomLinkFinder {
    private static let patterns: [NSRegularExpression] = {
        let raw = [
            #"https?://[\w.-]*zoom\.us/j/[^\s<>\"']+"#,
            #"https?://[\w.-]*zoom\.us/my/[^\s<>\"']+"#,
            #"https?://[\w.-]*zoom\.us/w/[^\s<>\"']+"#,
            #"https?://[\w.-]*zoom\.us/s/[^\s<>\"']+"#
        ]
        return raw.compactMap { try? NSRegularExpression(pattern: $0, options: .caseInsensitive) }
    }()

    static func find(url: URL?, location: String?, notes: String?) -> URL? {
        if let url, isZoom(url) { return sanitize(url) }

        let blobs = [location, notes].compactMap { $0 }
        for blob in blobs {
            if let found = firstMatch(in: blob) { return found }
        }
        return nil
    }

    private static func isZoom(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return host == "zoom.us" || host.hasSuffix(".zoom.us")
    }

    private static func firstMatch(in text: String) -> URL? {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        for re in patterns {
            if let match = re.firstMatch(in: text, options: [], range: range),
               let swiftRange = Range(match.range, in: text) {
                var s = String(text[swiftRange])
                while s.last.map({ ".,);]>\"'".contains($0) }) == true {
                    s.removeLast()
                }
                if let url = URL(string: s), isZoom(url) {
                    return sanitize(url)
                }
            }
        }
        return nil
    }

    private static func sanitize(_ url: URL) -> URL {
        url
    }
}
