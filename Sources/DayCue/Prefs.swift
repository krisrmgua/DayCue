import Foundation

enum Prefs {
    private static let defaults = UserDefaults.standard

    private enum Key {
        static let cueMinutes = "cueMinutesBefore"
        static let cueEnabled = "cueEnabled"
        static let panelX = "countdownPanelX"
        static let panelY = "countdownPanelY"
        static let launchAtLogin = "launchAtLogin"
        static let showTimeline = "showTimeline"
        static let workdayStart = "workdayStartHour"
        static let workdayEnd = "workdayEndHour"
        static let menuBarIcon = "menuBarIcon"
        static let disabledCalendars = "disabledCalendarIDs"
        static let calendarColors = "calendarColorOverrides"
        static let zoomOutline = "zoomOutlineColor"
        static let nonZoomOutline = "nonZoomOutlineColor"
    }

    private static let defaultZoomOutline = CalendarTint(red: 0.00, green: 0.48, blue: 1.00)      // Theme.neonBlue
    private static let defaultNonZoomOutline = CalendarTint(red: 0.00, green: 0.90, blue: 0.74)  // Theme.neonTeal

    /// Minutes before a meeting when the floating cue appears.
    static var cueMinutesBefore: Int {
        get {
            let v = defaults.object(forKey: Key.cueMinutes) as? Int
            return v ?? 5
        }
        set { defaults.set(max(1, min(60, newValue)), forKey: Key.cueMinutes) }
    }

    static var cueEnabled: Bool {
        get {
            if defaults.object(forKey: Key.cueEnabled) == nil { return true }
            return defaults.bool(forKey: Key.cueEnabled)
        }
        set { defaults.set(newValue, forKey: Key.cueEnabled) }
    }

    static var countdownOrigin: CGPoint? {
        get {
            guard defaults.object(forKey: Key.panelX) != nil,
                  defaults.object(forKey: Key.panelY) != nil else { return nil }
            return CGPoint(
                x: defaults.double(forKey: Key.panelX),
                y: defaults.double(forKey: Key.panelY)
            )
        }
        set {
            if let newValue {
                defaults.set(newValue.x, forKey: Key.panelX)
                defaults.set(newValue.y, forKey: Key.panelY)
            } else {
                defaults.removeObject(forKey: Key.panelX)
                defaults.removeObject(forKey: Key.panelY)
            }
        }
    }

    static var launchAtLogin: Bool {
        get { defaults.bool(forKey: Key.launchAtLogin) }
        set { defaults.set(newValue, forKey: Key.launchAtLogin) }
    }

    static var showTimeline: Bool {
        get {
            if defaults.object(forKey: Key.showTimeline) == nil { return true }
            return defaults.bool(forKey: Key.showTimeline)
        }
        set { defaults.set(newValue, forKey: Key.showTimeline) }
    }

    static var workdayStartHour: Int {
        get {
            let v = defaults.object(forKey: Key.workdayStart) as? Int
            return v ?? 9
        }
        set { defaults.set(max(0, min(22, newValue)), forKey: Key.workdayStart) }
    }

    static var workdayEndHour: Int {
        get {
            let v = defaults.object(forKey: Key.workdayEnd) as? Int
            return v ?? 17
        }
        set { defaults.set(max(1, min(23, newValue)), forKey: Key.workdayEnd) }
    }

    static var menuBarIcon: MenuBarIconChoice {
        get {
            if let raw = defaults.string(forKey: Key.menuBarIcon),
               let choice = MenuBarIconChoice(rawValue: raw) {
                return choice
            }
            return .default
        }
        set {
            defaults.set(newValue.rawValue, forKey: Key.menuBarIcon)
            NotificationCenter.default.post(name: .dayCueMenuBarIconChanged, object: nil)
        }
    }

    /// Calendar identifiers the user turned off in Preferences. Missing = enabled.
    static var disabledCalendarIDs: Set<String> {
        get { Set(defaults.stringArray(forKey: Key.disabledCalendars) ?? []) }
        set {
            defaults.set(Array(newValue).sorted(), forKey: Key.disabledCalendars)
            NotificationCenter.default.post(name: .dayCueCalendarsChanged, object: nil)
        }
    }

    static func isCalendarEnabled(_ calendarID: String) -> Bool {
        !disabledCalendarIDs.contains(calendarID)
    }

    static func setCalendarEnabled(_ calendarID: String, enabled: Bool) {
        var disabled = disabledCalendarIDs
        if enabled {
            disabled.remove(calendarID)
        } else {
            disabled.insert(calendarID)
        }
        disabledCalendarIDs = disabled
    }

    /// Per-calendar fill overrides as `#RRGGBB` keyed by calendar identifier.
    private static var calendarColorOverrides: [String: String] {
        get { defaults.dictionary(forKey: Key.calendarColors) as? [String: String] ?? [:] }
        set {
            defaults.set(newValue, forKey: Key.calendarColors)
            NotificationCenter.default.post(name: .dayCueCalendarsChanged, object: nil)
        }
    }

    static func hasCalendarColorOverride(_ calendarID: String) -> Bool {
        calendarColorOverrides[calendarID] != nil
    }

    static func resolvedCalendarTint(id calendarID: String, system: CalendarTint) -> CalendarTint {
        if let hex = calendarColorOverrides[calendarID], let tint = CalendarTint(hex: hex) {
            return tint
        }
        return system
    }

    static func setCalendarColor(_ calendarID: String, tint: CalendarTint) {
        var map = calendarColorOverrides
        map[calendarID] = tint.hex
        calendarColorOverrides = map
    }

    static func clearCalendarColor(_ calendarID: String) {
        var map = calendarColorOverrides
        map.removeValue(forKey: calendarID)
        calendarColorOverrides = map
    }

    static var zoomOutlineTint: CalendarTint {
        get {
            if let hex = defaults.string(forKey: Key.zoomOutline),
               let tint = CalendarTint(hex: hex) {
                return tint
            }
            return defaultZoomOutline
        }
        set {
            defaults.set(newValue.hex, forKey: Key.zoomOutline)
            NotificationCenter.default.post(name: .dayCueCalendarsChanged, object: nil)
        }
    }

    static var nonZoomOutlineTint: CalendarTint {
        get {
            if let hex = defaults.string(forKey: Key.nonZoomOutline),
               let tint = CalendarTint(hex: hex) {
                return tint
            }
            return defaultNonZoomOutline
        }
        set {
            defaults.set(newValue.hex, forKey: Key.nonZoomOutline)
            NotificationCenter.default.post(name: .dayCueCalendarsChanged, object: nil)
        }
    }

    static var hasZoomOutlineOverride: Bool {
        defaults.string(forKey: Key.zoomOutline) != nil
    }

    static var hasNonZoomOutlineOverride: Bool {
        defaults.string(forKey: Key.nonZoomOutline) != nil
    }

    static func resetZoomOutline() {
        defaults.removeObject(forKey: Key.zoomOutline)
        NotificationCenter.default.post(name: .dayCueCalendarsChanged, object: nil)
    }

    static func resetNonZoomOutline() {
        defaults.removeObject(forKey: Key.nonZoomOutline)
        NotificationCenter.default.post(name: .dayCueCalendarsChanged, object: nil)
    }
}
