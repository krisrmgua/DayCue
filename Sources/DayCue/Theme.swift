import SwiftUI
import AppKit

/// Selectable DayCue popover / floating-UI visual themes.
enum DayCueAppearance: String, CaseIterable, Identifiable {
    case midnightGlass
    case warmGraphite
    case oceanBlue
    case tealTerminal
    case softLight
    case violetNight
    case copperDark
    case nativeMacOS

    var id: String { rawValue }

    var title: String {
        switch self {
        case .midnightGlass: return "Midnight Glass"
        case .warmGraphite: return "Warm Graphite"
        case .oceanBlue: return "Ocean Blue"
        case .tealTerminal: return "Teal Terminal"
        case .softLight: return "Soft Light"
        case .violetNight: return "Violet Night"
        case .copperDark: return "Copper Dark"
        case .nativeMacOS: return "Native macOS"
        }
    }

    /// Compact swatches for the Preferences picker.
    var previewColors: (surface: Color, accent: Color, secondary: Color) {
        let p = Theme.palette(for: self)
        return (p.surface, p.accent, p.secondaryAccent)
    }
}

/// Resolved color tokens for one appearance.
struct AppearancePalette {
    var surface: Color
    var secondarySurface: Color
    var panelBorder: Color
    var separator: Color
    var primaryText: Color
    var mutedText: Color
    var accent: Color
    var secondaryAccent: Color
    var positive: Color
    var warning: Color
    var danger: Color
    var hoverFill: Color
    var hoverBorder: Color
    var ticketKey: Color
    var timelineStroke: Color
    var zoomBlue: Color
    var todayGreen: Color
    var floatingInMeetingGold: Color
    var surfaceTintOpacity: Double
    var usesMaterial: Bool
    var prefersDark: Bool
    var cornerRadius: CGFloat
    var statusDone: Color
    var statusInProgress: Color
    var statusNew: Color
    var statusBlocked: Color
    var statusReview: Color
    var statusFallback: Color
}

enum Theme {
    // Legacy neon constants (still used by menu-bar icon gradients / flash).
    static let neonBlue = Color(red: 0.00, green: 0.48, blue: 1.00)
    static let neonTeal = Color(red: 0.00, green: 0.90, blue: 0.74)
    static let neonPurple = Color(red: 0.54, green: 0.17, blue: 0.89)
    static let neonOrange = Color(red: 1.00, green: 0.55, blue: 0.00)
    static let neonYellow = Color(red: 1.00, green: 0.84, blue: 0.00)

    static let popoverWidth: CGFloat = 380
    static let floatingTimelineWidth: CGFloat = 227
    static let nowNeedle = Color.white
    static let nowNeedleHalo = Color.black.opacity(0.82)

    static var appearance: DayCueAppearance { Prefs.appearance }

    static var palette: AppearancePalette { palette(for: appearance) }

    static var accent: Color { palette.accent }
    static var zoomBlue: Color { palette.zoomBlue }
    static var timelineStroke: Color { palette.timelineStroke }
    static var brandCoral: Color { palette.warning }
    static var brandAmber: Color { palette.secondaryAccent }
    static var brandTeal: Color { palette.positive }
    static var todayGreen: Color { palette.todayGreen }
    static var muted: Color { palette.mutedText }
    static var card: Color { palette.secondarySurface }
    static var floatingInMeetingGold: Color { palette.floatingInMeetingGold }
    static var jiraTicketKey: Color { palette.ticketKey }
    static var panelBorder: Color { palette.panelBorder }
    static var separator: Color { palette.separator }
    static var primaryText: Color { palette.primaryText }
    static var hoverFill: Color { palette.hoverFill }
    static var hoverBorder: Color { palette.hoverBorder }
    static var cornerRadius: CGFloat { palette.cornerRadius }
    static var prefersDark: Bool { palette.prefersDark }

    static func jiraStatusColor(status: String, category: String) -> Color {
        let p = palette
        switch category.lowercased() {
        case "done": return p.statusDone
        case "indeterminate": return p.statusInProgress
        case "new": return p.statusNew
        default: break
        }
        let s = status.lowercased()
        if s.contains("block") || s.contains("imped") { return p.statusBlocked }
        if s.contains("review") || s.contains("qa") || s.contains("test") { return p.statusReview }
        if s.contains("progress") || s.contains("doing") || s.contains("dev") { return p.statusInProgress }
        if s.contains("done") || s.contains("closed") || s.contains("resolved") || s.contains("complete") {
            return p.statusDone
        }
        if s.contains("to do") || s.contains("todo") || s.contains("backlog") || s.contains("open") {
            return p.statusNew
        }
        return p.statusFallback
    }

    /// Shared popover / panel chrome: material + themed tint.
    @ViewBuilder
    static func chromeBackground() -> some View {
        let p = palette
        ZStack {
            if p.usesMaterial {
                Rectangle().fill(.regularMaterial)
            }
            Rectangle().fill(p.surface.opacity(p.surfaceTintOpacity))
        }
        .ignoresSafeArea()
    }

    static var nsNeonBlue: NSColor { NSColor(calibratedRed: 0.00, green: 0.48, blue: 1.00, alpha: 1) }
    static var nsNeonTeal: NSColor { NSColor(calibratedRed: 0.00, green: 0.90, blue: 0.74, alpha: 1) }
    static var nsFlashOrange: NSColor { NSColor(calibratedRed: 1.00, green: 0.55, blue: 0.00, alpha: 1) }
    static var nsFlashRed: NSColor { NSColor(calibratedRed: 1.00, green: 0.23, blue: 0.19, alpha: 1) }
    static var nsPulseYellow: NSColor { NSColor(calibratedRed: 1.00, green: 0.84, blue: 0.00, alpha: 1) }
    static var nsPulseGreen: NSColor { NSColor(calibratedRed: 0.00, green: 0.90, blue: 0.74, alpha: 1) }

    static func palette(for appearance: DayCueAppearance) -> AppearancePalette {
        switch appearance {
        case .nativeMacOS:
            return AppearancePalette(
                surface: Color(nsColor: .windowBackgroundColor),
                secondarySurface: Color(nsColor: .controlBackgroundColor),
                panelBorder: Color.primary.opacity(0.14),
                separator: Color.primary.opacity(0.10),
                primaryText: Color.primary,
                mutedText: Color.secondary,
                accent: neonBlue,
                secondaryAccent: neonYellow,
                positive: neonTeal,
                warning: neonOrange,
                danger: Color(red: 1.00, green: 0.23, blue: 0.19),
                hoverFill: neonBlue.opacity(0.14),
                hoverBorder: neonBlue.opacity(0.28),
                ticketKey: Color(red: 0.45, green: 0.72, blue: 1.00),
                timelineStroke: neonTeal,
                zoomBlue: neonBlue,
                todayGreen: neonTeal,
                floatingInMeetingGold: Color(red: 0.83, green: 0.65, blue: 0.15),
                surfaceTintOpacity: 0.88,
                usesMaterial: true,
                prefersDark: true,
                cornerRadius: 8,
                statusDone: neonTeal,
                statusInProgress: neonOrange,
                statusNew: Color.secondary,
                statusBlocked: Color(red: 1.00, green: 0.23, blue: 0.19),
                statusReview: neonPurple,
                statusFallback: neonYellow
            )
        case .midnightGlass:
            return AppearancePalette(
                surface: Color(red: 0.05, green: 0.06, blue: 0.10),
                secondarySurface: Color(red: 0.10, green: 0.12, blue: 0.18),
                panelBorder: Color.white.opacity(0.12),
                separator: Color.white.opacity(0.10),
                primaryText: Color(red: 0.92, green: 0.94, blue: 0.98),
                mutedText: Color(red: 0.62, green: 0.68, blue: 0.78),
                accent: Color(red: 0.20, green: 0.85, blue: 0.78),
                secondaryAccent: Color(red: 0.62, green: 0.40, blue: 0.98),
                positive: Color(red: 0.20, green: 0.85, blue: 0.78),
                warning: Color(red: 1.00, green: 0.55, blue: 0.20),
                danger: Color(red: 1.00, green: 0.35, blue: 0.40),
                hoverFill: Color(red: 0.20, green: 0.85, blue: 0.78).opacity(0.16),
                hoverBorder: Color(red: 0.62, green: 0.40, blue: 0.98).opacity(0.45),
                ticketKey: Color(red: 0.55, green: 0.82, blue: 1.00),
                timelineStroke: Color(red: 0.20, green: 0.85, blue: 0.78),
                zoomBlue: Color(red: 0.25, green: 0.55, blue: 1.00),
                todayGreen: Color(red: 0.20, green: 0.85, blue: 0.78),
                floatingInMeetingGold: Color(red: 0.90, green: 0.72, blue: 0.25),
                surfaceTintOpacity: 0.82,
                usesMaterial: true,
                prefersDark: true,
                cornerRadius: 10,
                statusDone: Color(red: 0.20, green: 0.85, blue: 0.78),
                statusInProgress: Color(red: 1.00, green: 0.55, blue: 0.20),
                statusNew: Color(red: 0.62, green: 0.68, blue: 0.78),
                statusBlocked: Color(red: 1.00, green: 0.35, blue: 0.40),
                statusReview: Color(red: 0.62, green: 0.40, blue: 0.98),
                statusFallback: Color(red: 1.00, green: 0.84, blue: 0.30)
            )
        case .warmGraphite:
            return AppearancePalette(
                surface: Color(red: 0.14, green: 0.13, blue: 0.12),
                secondarySurface: Color(red: 0.20, green: 0.18, blue: 0.16),
                panelBorder: Color(red: 0.45, green: 0.35, blue: 0.25).opacity(0.45),
                separator: Color.white.opacity(0.10),
                primaryText: Color(red: 0.96, green: 0.93, blue: 0.88),
                mutedText: Color(red: 0.72, green: 0.66, blue: 0.58),
                accent: Color(red: 1.00, green: 0.58, blue: 0.28),
                secondaryAccent: Color(red: 1.00, green: 0.42, blue: 0.35),
                positive: Color(red: 0.55, green: 0.82, blue: 0.55),
                warning: Color(red: 1.00, green: 0.58, blue: 0.28),
                danger: Color(red: 0.95, green: 0.30, blue: 0.28),
                hoverFill: Color(red: 1.00, green: 0.58, blue: 0.28).opacity(0.16),
                hoverBorder: Color(red: 1.00, green: 0.42, blue: 0.35).opacity(0.40),
                ticketKey: Color(red: 1.00, green: 0.72, blue: 0.45),
                timelineStroke: Color(red: 1.00, green: 0.58, blue: 0.28),
                zoomBlue: Color(red: 0.35, green: 0.55, blue: 0.95),
                todayGreen: Color(red: 0.55, green: 0.82, blue: 0.55),
                floatingInMeetingGold: Color(red: 0.90, green: 0.68, blue: 0.28),
                surfaceTintOpacity: 0.92,
                usesMaterial: true,
                prefersDark: true,
                cornerRadius: 8,
                statusDone: Color(red: 0.55, green: 0.82, blue: 0.55),
                statusInProgress: Color(red: 1.00, green: 0.58, blue: 0.28),
                statusNew: Color(red: 0.72, green: 0.66, blue: 0.58),
                statusBlocked: Color(red: 0.95, green: 0.30, blue: 0.28),
                statusReview: Color(red: 0.85, green: 0.55, blue: 0.95),
                statusFallback: Color(red: 1.00, green: 0.82, blue: 0.40)
            )
        case .oceanBlue:
            return AppearancePalette(
                surface: Color(red: 0.05, green: 0.12, blue: 0.22),
                secondarySurface: Color(red: 0.08, green: 0.18, blue: 0.32),
                panelBorder: Color(red: 0.25, green: 0.55, blue: 0.90).opacity(0.35),
                separator: Color.white.opacity(0.10),
                primaryText: Color(red: 0.90, green: 0.95, blue: 1.00),
                mutedText: Color(red: 0.58, green: 0.72, blue: 0.85),
                accent: Color(red: 0.20, green: 0.72, blue: 1.00),
                secondaryAccent: Color(red: 0.35, green: 0.55, blue: 1.00),
                positive: Color(red: 0.25, green: 0.90, blue: 0.85),
                warning: Color(red: 1.00, green: 0.70, blue: 0.30),
                danger: Color(red: 1.00, green: 0.40, blue: 0.45),
                hoverFill: Color(red: 0.20, green: 0.72, blue: 1.00).opacity(0.18),
                hoverBorder: Color(red: 0.35, green: 0.55, blue: 1.00).opacity(0.45),
                ticketKey: Color(red: 0.55, green: 0.85, blue: 1.00),
                timelineStroke: Color(red: 0.25, green: 0.90, blue: 0.85),
                zoomBlue: Color(red: 0.20, green: 0.55, blue: 1.00),
                todayGreen: Color(red: 0.25, green: 0.90, blue: 0.85),
                floatingInMeetingGold: Color(red: 0.95, green: 0.75, blue: 0.30),
                surfaceTintOpacity: 0.90,
                usesMaterial: true,
                prefersDark: true,
                cornerRadius: 9,
                statusDone: Color(red: 0.25, green: 0.90, blue: 0.85),
                statusInProgress: Color(red: 1.00, green: 0.70, blue: 0.30),
                statusNew: Color(red: 0.58, green: 0.72, blue: 0.85),
                statusBlocked: Color(red: 1.00, green: 0.40, blue: 0.45),
                statusReview: Color(red: 0.55, green: 0.55, blue: 1.00),
                statusFallback: Color(red: 0.70, green: 0.85, blue: 1.00)
            )
        case .tealTerminal:
            return AppearancePalette(
                surface: Color(red: 0.02, green: 0.05, blue: 0.04),
                secondarySurface: Color(red: 0.05, green: 0.10, blue: 0.08),
                panelBorder: Color(red: 0.15, green: 0.85, blue: 0.45).opacity(0.35),
                separator: Color(red: 0.15, green: 0.85, blue: 0.45).opacity(0.18),
                primaryText: Color(red: 0.75, green: 1.00, blue: 0.82),
                mutedText: Color(red: 0.40, green: 0.70, blue: 0.50),
                accent: Color(red: 0.20, green: 0.95, blue: 0.55),
                secondaryAccent: Color(red: 0.55, green: 1.00, blue: 0.35),
                positive: Color(red: 0.20, green: 0.95, blue: 0.55),
                warning: Color(red: 0.95, green: 0.90, blue: 0.25),
                danger: Color(red: 1.00, green: 0.35, blue: 0.30),
                hoverFill: Color(red: 0.20, green: 0.95, blue: 0.55).opacity(0.14),
                hoverBorder: Color(red: 0.20, green: 0.95, blue: 0.55).opacity(0.45),
                ticketKey: Color(red: 0.45, green: 1.00, blue: 0.70),
                timelineStroke: Color(red: 0.20, green: 0.95, blue: 0.55),
                zoomBlue: Color(red: 0.15, green: 0.70, blue: 0.95),
                todayGreen: Color(red: 0.20, green: 0.95, blue: 0.55),
                floatingInMeetingGold: Color(red: 0.85, green: 0.95, blue: 0.30),
                surfaceTintOpacity: 0.94,
                usesMaterial: false,
                prefersDark: true,
                cornerRadius: 4,
                statusDone: Color(red: 0.20, green: 0.95, blue: 0.55),
                statusInProgress: Color(red: 0.95, green: 0.90, blue: 0.25),
                statusNew: Color(red: 0.40, green: 0.70, blue: 0.50),
                statusBlocked: Color(red: 1.00, green: 0.35, blue: 0.30),
                statusReview: Color(red: 0.55, green: 1.00, blue: 0.35),
                statusFallback: Color(red: 0.70, green: 1.00, blue: 0.55)
            )
        case .softLight:
            return AppearancePalette(
                surface: Color(red: 0.94, green: 0.95, blue: 0.97),
                secondarySurface: Color(red: 1.00, green: 1.00, blue: 1.00),
                panelBorder: Color.black.opacity(0.10),
                separator: Color.black.opacity(0.08),
                primaryText: Color(red: 0.12, green: 0.14, blue: 0.20),
                mutedText: Color(red: 0.42, green: 0.46, blue: 0.55),
                accent: Color(red: 0.35, green: 0.40, blue: 0.95),
                secondaryAccent: Color(red: 0.45, green: 0.35, blue: 0.90),
                positive: Color(red: 0.10, green: 0.65, blue: 0.50),
                warning: Color(red: 0.95, green: 0.50, blue: 0.15),
                danger: Color(red: 0.90, green: 0.25, blue: 0.25),
                hoverFill: Color(red: 0.35, green: 0.40, blue: 0.95).opacity(0.12),
                hoverBorder: Color(red: 0.35, green: 0.40, blue: 0.95).opacity(0.30),
                ticketKey: Color(red: 0.25, green: 0.40, blue: 0.90),
                timelineStroke: Color(red: 0.35, green: 0.40, blue: 0.95),
                zoomBlue: Color(red: 0.20, green: 0.45, blue: 0.95),
                todayGreen: Color(red: 0.10, green: 0.65, blue: 0.50),
                floatingInMeetingGold: Color(red: 0.85, green: 0.60, blue: 0.15),
                surfaceTintOpacity: 0.96,
                usesMaterial: true,
                prefersDark: false,
                cornerRadius: 10,
                statusDone: Color(red: 0.10, green: 0.65, blue: 0.50),
                statusInProgress: Color(red: 0.95, green: 0.50, blue: 0.15),
                statusNew: Color(red: 0.42, green: 0.46, blue: 0.55),
                statusBlocked: Color(red: 0.90, green: 0.25, blue: 0.25),
                statusReview: Color(red: 0.45, green: 0.35, blue: 0.90),
                statusFallback: Color(red: 0.75, green: 0.55, blue: 0.10)
            )
        case .violetNight:
            return AppearancePalette(
                surface: Color(red: 0.10, green: 0.06, blue: 0.16),
                secondarySurface: Color(red: 0.16, green: 0.10, blue: 0.24),
                panelBorder: Color(red: 0.70, green: 0.45, blue: 1.00).opacity(0.30),
                separator: Color.white.opacity(0.10),
                primaryText: Color(red: 0.95, green: 0.92, blue: 1.00),
                mutedText: Color(red: 0.72, green: 0.65, blue: 0.85),
                accent: Color(red: 0.72, green: 0.45, blue: 1.00),
                secondaryAccent: Color(red: 0.40, green: 0.95, blue: 0.75),
                positive: Color(red: 0.40, green: 0.95, blue: 0.75),
                warning: Color(red: 1.00, green: 0.60, blue: 0.35),
                danger: Color(red: 1.00, green: 0.40, blue: 0.55),
                hoverFill: Color(red: 0.72, green: 0.45, blue: 1.00).opacity(0.18),
                hoverBorder: Color(red: 0.40, green: 0.95, blue: 0.75).opacity(0.40),
                ticketKey: Color(red: 0.82, green: 0.70, blue: 1.00),
                timelineStroke: Color(red: 0.40, green: 0.95, blue: 0.75),
                zoomBlue: Color(red: 0.45, green: 0.50, blue: 1.00),
                todayGreen: Color(red: 0.40, green: 0.95, blue: 0.75),
                floatingInMeetingGold: Color(red: 0.95, green: 0.75, blue: 0.35),
                surfaceTintOpacity: 0.90,
                usesMaterial: true,
                prefersDark: true,
                cornerRadius: 10,
                statusDone: Color(red: 0.40, green: 0.95, blue: 0.75),
                statusInProgress: Color(red: 1.00, green: 0.60, blue: 0.35),
                statusNew: Color(red: 0.72, green: 0.65, blue: 0.85),
                statusBlocked: Color(red: 1.00, green: 0.40, blue: 0.55),
                statusReview: Color(red: 0.72, green: 0.45, blue: 1.00),
                statusFallback: Color(red: 1.00, green: 0.85, blue: 0.45)
            )
        case .copperDark:
            return AppearancePalette(
                surface: Color(red: 0.12, green: 0.09, blue: 0.07),
                secondarySurface: Color(red: 0.18, green: 0.14, blue: 0.10),
                panelBorder: Color(red: 0.85, green: 0.55, blue: 0.30).opacity(0.35),
                separator: Color.white.opacity(0.09),
                primaryText: Color(red: 0.97, green: 0.92, blue: 0.85),
                mutedText: Color(red: 0.72, green: 0.62, blue: 0.50),
                accent: Color(red: 0.90, green: 0.55, blue: 0.28),
                secondaryAccent: Color(red: 0.95, green: 0.78, blue: 0.35),
                positive: Color(red: 0.55, green: 0.78, blue: 0.45),
                warning: Color(red: 0.90, green: 0.55, blue: 0.28),
                danger: Color(red: 0.95, green: 0.35, blue: 0.28),
                hoverFill: Color(red: 0.90, green: 0.55, blue: 0.28).opacity(0.16),
                hoverBorder: Color(red: 0.95, green: 0.78, blue: 0.35).opacity(0.40),
                ticketKey: Color(red: 0.95, green: 0.72, blue: 0.45),
                timelineStroke: Color(red: 0.90, green: 0.55, blue: 0.28),
                zoomBlue: Color(red: 0.40, green: 0.55, blue: 0.90),
                todayGreen: Color(red: 0.55, green: 0.78, blue: 0.45),
                floatingInMeetingGold: Color(red: 0.92, green: 0.72, blue: 0.28),
                surfaceTintOpacity: 0.93,
                usesMaterial: true,
                prefersDark: true,
                cornerRadius: 8,
                statusDone: Color(red: 0.55, green: 0.78, blue: 0.45),
                statusInProgress: Color(red: 0.90, green: 0.55, blue: 0.28),
                statusNew: Color(red: 0.72, green: 0.62, blue: 0.50),
                statusBlocked: Color(red: 0.95, green: 0.35, blue: 0.28),
                statusReview: Color(red: 0.85, green: 0.60, blue: 0.95),
                statusFallback: Color(red: 0.95, green: 0.78, blue: 0.35)
            )
        }
    }
}
