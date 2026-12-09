import SwiftUI
import AppKit

enum Theme {
    // Neon palette from the polished menubar icon set
    static let neonBlue = Color(red: 0.00, green: 0.48, blue: 1.00)      // #007BFF
    static let neonTeal = Color(red: 0.00, green: 0.90, blue: 0.74)      // #00E5BC
    static let neonPurple = Color(red: 0.54, green: 0.17, blue: 0.89)    // #8A2BE2
    static let neonOrange = Color(red: 1.00, green: 0.55, blue: 0.00)    // #FF8C00
    static let neonYellow = Color(red: 1.00, green: 0.84, blue: 0.00)    // #FFD700

    static let accent = neonBlue
    static let zoomBlue = neonBlue
    static let timelineStroke = neonTeal
    /// Now-needle core — high contrast on any calendar / Zoom pill color.
    static let nowNeedle = Color.white
    static let nowNeedleHalo = Color.black.opacity(0.82)
    static let brandCoral = neonOrange
    static let brandAmber = neonYellow
    static let brandTeal = neonTeal
    /// “Today” label / navigator when viewing the current day.
    static let todayGreen = neonTeal
    static let muted = Color.secondary
    static let card = Color(nsColor: .controlBackgroundColor)
    static let popoverWidth: CGFloat = 380
    /// Compact always-on-top strip (~2/3 of the original 340pt width).
    static let floatingTimelineWidth: CGFloat = 227
    /// Floating strip border pulse while a meeting is in progress.
    static let floatingInMeetingGold = Color(red: 0.83, green: 0.65, blue: 0.15)

    /// Ticket key in the menu — lighter than accent so status pills stand out.
    static let jiraTicketKey = Color(red: 0.45, green: 0.72, blue: 1.00)

    /// Jira status tint — category first, then common status-name fallbacks.
    /// In Progress uses amber so it does not collide with the ticket-key blue.
    static func jiraStatusColor(status: String, category: String) -> Color {
        switch category.lowercased() {
        case "done": return neonTeal
        case "indeterminate": return neonOrange
        case "new": return muted
        default: break
        }
        let s = status.lowercased()
        if s.contains("block") || s.contains("imped") { return Color(red: 1.00, green: 0.23, blue: 0.19) }
        if s.contains("review") || s.contains("qa") || s.contains("test") { return neonPurple }
        if s.contains("progress") || s.contains("doing") || s.contains("dev") { return neonOrange }
        if s.contains("done") || s.contains("closed") || s.contains("resolved") || s.contains("complete") {
            return neonTeal
        }
        if s.contains("to do") || s.contains("todo") || s.contains("backlog") || s.contains("open") {
            return muted
        }
        return neonYellow
    }

    static var nsNeonBlue: NSColor { NSColor(calibratedRed: 0.00, green: 0.48, blue: 1.00, alpha: 1) }
    static var nsNeonTeal: NSColor { NSColor(calibratedRed: 0.00, green: 0.90, blue: 0.74, alpha: 1) }
    /// Cue flash — before meeting start.
    static var nsFlashOrange: NSColor { NSColor(calibratedRed: 1.00, green: 0.55, blue: 0.00, alpha: 1) }
    /// Cue flash — meeting in progress (when in-meeting yellow/green pulse is off).
    static var nsFlashRed: NSColor { NSColor(calibratedRed: 1.00, green: 0.23, blue: 0.19, alpha: 1) }
    /// In-meeting pulse endpoints.
    static var nsPulseYellow: NSColor { NSColor(calibratedRed: 1.00, green: 0.84, blue: 0.00, alpha: 1) }
    static var nsPulseGreen: NSColor { NSColor(calibratedRed: 0.00, green: 0.90, blue: 0.74, alpha: 1) }
}
