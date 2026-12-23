import Foundation

enum Prefs {
    private static let defaults = UserDefaults.standard

    /// UserDefaults keys shared with `@AppStorage` so SwiftUI views refresh live.
    enum Key {
        static let cueMinutes = "cueMinutesBefore"
        static let cueEnabled = "cueEnabled"
        static let panelX = "countdownPanelX"
        static let panelY = "countdownPanelY"
        static let launchAtLogin = "launchAtLogin"
        static let showTimeline = "showTimeline"
        static let floatingTimeline = "floatingTimelineEnabled"
        static let floatingTimelineX = "floatingTimelineX"
        static let floatingTimelineY = "floatingTimelineY"
        static let workdayStart = "workdayStartHour"
        static let workdayEnd = "workdayEndHour"
        static let menuBarIcon = "menuBarIcon"
        static let menuBarIconWhite = "menuBarIconWhite"
        static let menuBarIconDarkBackground = "menuBarIconDarkBackground"
        static let menuBarIconFlashCue = "menuBarIconFlashCue"
        static let menuBarIconFlashInMeeting = "menuBarIconFlashInMeeting"
        static let disabledCalendars = "disabledCalendarIDs"
        static let alertMutedCalendars = "alertMutedCalendarIDs"
        static let calendarColors = "calendarColorOverrides"
        static let showTimelineZoomIcon = "showTimelineZoomIcon"
        static let alertEnabled = "alertEnabled"
        static let alertMinutes = "alertMinutesBefore"
        static let alertSound = "alertSound"
        static let alertRepeatCount = "alertRepeatCount"
        static let jiraEnabled = "jiraEnabled"
        static let jiraAccountEmail = "jiraAccountEmail"
        static let jiraSiteURL = "jiraSiteURL"
        static let jiraAssignedToMeOnly = "jiraAssignedToMeOnly"
        static let jiraMaxIssues = "jiraMaxIssues"
        static let jiraTicketSource = "jiraTicketSource"
        static let jiraCustomJQL = "jiraCustomJQL"
        static let appearance = "dayCueAppearance"
    }

    static func notifyAppearanceChanged() {
        NotificationCenter.default.post(name: .dayCueCalendarsChanged, object: nil)
    }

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
        set {
            defaults.set(newValue, forKey: Key.showTimeline)
            notifyAppearanceChanged()
        }
    }

    /// Always-on-top floating window showing today’s day strip.
    static var floatingTimelineEnabled: Bool {
        get { defaults.bool(forKey: Key.floatingTimeline) }
        set {
            defaults.set(newValue, forKey: Key.floatingTimeline)
            NotificationCenter.default.post(name: .dayCueFloatingTimelineChanged, object: nil)
        }
    }

    static var floatingTimelineOrigin: CGPoint? {
        get {
            guard defaults.object(forKey: Key.floatingTimelineX) != nil,
                  defaults.object(forKey: Key.floatingTimelineY) != nil else { return nil }
            return CGPoint(
                x: defaults.double(forKey: Key.floatingTimelineX),
                y: defaults.double(forKey: Key.floatingTimelineY)
            )
        }
        set {
            if let newValue {
                defaults.set(newValue.x, forKey: Key.floatingTimelineX)
                defaults.set(newValue.y, forKey: Key.floatingTimelineY)
            } else {
                defaults.removeObject(forKey: Key.floatingTimelineX)
                defaults.removeObject(forKey: Key.floatingTimelineY)
            }
        }
    }

    static var workdayStartHour: Int {
        get {
            let v = defaults.object(forKey: Key.workdayStart) as? Int
            return v ?? 9
        }
        set {
            defaults.set(max(0, min(22, newValue)), forKey: Key.workdayStart)
            notifyAppearanceChanged()
        }
    }

    static var workdayEndHour: Int {
        get {
            let v = defaults.object(forKey: Key.workdayEnd) as? Int
            return v ?? 17
        }
        set {
            defaults.set(max(1, min(23, newValue)), forKey: Key.workdayEnd)
            notifyAppearanceChanged()
        }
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

    /// Menu bar glyph drawn from the white icon set instead of the colored art.
    static var menuBarIconWhite: Bool {
        get {
            if defaults.object(forKey: Key.menuBarIconWhite) == nil { return true }
            return defaults.bool(forKey: Key.menuBarIconWhite)
        }
        set {
            defaults.set(newValue, forKey: Key.menuBarIconWhite)
            if !menuBarIconUsesMonochromeGlyph {
                // Flash effects need a monochrome glyph (white set and/or dark backdrop).
                defaults.set(false, forKey: Key.menuBarIconFlashCue)
                defaults.set(false, forKey: Key.menuBarIconFlashInMeeting)
            }
            NotificationCenter.default.post(name: .dayCueMenuBarIconChanged, object: nil)
        }
    }

    /// Black 55% capsule behind the menu bar glyph (same idea as Repoes Sweep).
    static var menuBarIconDarkBackground: Bool {
        get { defaults.bool(forKey: Key.menuBarIconDarkBackground) }
        set {
            defaults.set(newValue, forKey: Key.menuBarIconDarkBackground)
            if !menuBarIconUsesMonochromeGlyph {
                defaults.set(false, forKey: Key.menuBarIconFlashCue)
                defaults.set(false, forKey: Key.menuBarIconFlashInMeeting)
            }
            NotificationCenter.default.post(name: .dayCueMenuBarIconChanged, object: nil)
        }
    }

    /// White glyph and/or dark backdrop — flash tints only look right on monochrome art.
    static var menuBarIconUsesMonochromeGlyph: Bool {
        menuBarIconWhite || menuBarIconDarkBackground
    }

    /// Flash the white menu bar icon while the floating cue is visible (orange → red once started).
    static var menuBarIconFlashCue: Bool {
        get { defaults.bool(forKey: Key.menuBarIconFlashCue) }
        set {
            defaults.set(newValue && menuBarIconUsesMonochromeGlyph, forKey: Key.menuBarIconFlashCue)
            NotificationCenter.default.post(name: .dayCueMenuBarIconChanged, object: nil)
        }
    }

    /// Pulse yellow ↔ green on the white menu bar icon while a meeting is in progress.
    static var menuBarIconFlashInMeeting: Bool {
        get { defaults.bool(forKey: Key.menuBarIconFlashInMeeting) }
        set {
            defaults.set(newValue && menuBarIconUsesMonochromeGlyph, forKey: Key.menuBarIconFlashInMeeting)
            NotificationCenter.default.post(name: .dayCueMenuBarIconChanged, object: nil)
        }
    }

    /// Calendar identifiers the user turned off in Preferences. Missing = enabled.
    static var disabledCalendarIDs: Set<String> {
        get { Set(defaults.stringArray(forKey: Key.disabledCalendars) ?? []) }
        set {
            defaults.set(Array(newValue).sorted(), forKey: Key.disabledCalendars)
            notifyAppearanceChanged()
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

    /// Calendars that still show in the list/strip but skip cue + alert sound.
    static var alertMutedCalendarIDs: Set<String> {
        get { Set(defaults.stringArray(forKey: Key.alertMutedCalendars) ?? []) }
        set { defaults.set(Array(newValue).sorted(), forKey: Key.alertMutedCalendars) }
    }

    static func isCalendarAlertEnabled(_ calendarID: String) -> Bool {
        !alertMutedCalendarIDs.contains(calendarID)
    }

    static func setCalendarAlertEnabled(_ calendarID: String, enabled: Bool) {
        var muted = alertMutedCalendarIDs
        if enabled {
            muted.remove(calendarID)
        } else {
            muted.insert(calendarID)
        }
        alertMutedCalendarIDs = muted
    }

    /// Per-calendar fill overrides as `#RRGGBB` keyed by calendar identifier.
    private static var calendarColorOverrides: [String: String] {
        get { defaults.dictionary(forKey: Key.calendarColors) as? [String: String] ?? [:] }
        set {
            defaults.set(newValue, forKey: Key.calendarColors)
            notifyAppearanceChanged()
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

    static var showTimelineZoomIcon: Bool {
        get {
            if defaults.object(forKey: Key.showTimelineZoomIcon) == nil { return true }
            return defaults.bool(forKey: Key.showTimelineZoomIcon)
        }
        set {
            defaults.set(newValue, forKey: Key.showTimelineZoomIcon)
            notifyAppearanceChanged()
        }
    }

    /// Play a sound before a meeting starts.
    static var alertEnabled: Bool {
        get {
            if defaults.object(forKey: Key.alertEnabled) == nil { return true }
            return defaults.bool(forKey: Key.alertEnabled)
        }
        set { defaults.set(newValue, forKey: Key.alertEnabled) }
    }

    /// 0 = at start. Clamped to 0...10.
    static var alertMinutesBefore: Int {
        get {
            let v = defaults.object(forKey: Key.alertMinutes) as? Int
            return v ?? 0
        }
        set { defaults.set(max(0, min(10, newValue)), forKey: Key.alertMinutes) }
    }

    static var alertSound: AlertSound {
        get {
            if let raw = defaults.string(forKey: Key.alertSound),
               let sound = AlertSound(rawValue: raw) {
                return sound
            }
            return .hero
        }
        set { defaults.set(newValue.rawValue, forKey: Key.alertSound) }
    }

    /// How many times to play the alert back-to-back. Default 3, max 10.
    static var alertRepeatCount: Int {
        get {
            let v = defaults.object(forKey: Key.alertRepeatCount) as? Int
            return v ?? 3
        }
        set { defaults.set(max(1, min(10, newValue)), forKey: Key.alertRepeatCount) }
    }

    /// Show Jira tickets under the meeting list.
    static var jiraEnabled: Bool {
        get { defaults.bool(forKey: Key.jiraEnabled) }
        set {
            defaults.set(newValue, forKey: Key.jiraEnabled)
            NotificationCenter.default.post(name: .dayCueJiraChanged, object: nil)
        }
    }

    /// Which Jira query feeds the menu list. Missing / invalid → active sprint.
    static var jiraTicketSource: JiraTicketSource {
        get {
            guard let raw = defaults.string(forKey: Key.jiraTicketSource),
                  let value = JiraTicketSource(rawValue: raw) else {
                return .activeSprint
            }
            return value
        }
        set {
            defaults.set(newValue.rawValue, forKey: Key.jiraTicketSource)
            NotificationCenter.default.post(name: .dayCueJiraChanged, object: nil)
        }
    }

    /// Used when `jiraTicketSource == .customJQL`.
    static var jiraCustomJQL: String {
        get { defaults.string(forKey: Key.jiraCustomJQL) ?? "" }
        set {
            defaults.set(newValue, forKey: Key.jiraCustomJQL)
            NotificationCenter.default.post(name: .dayCueJiraChanged, object: nil)
        }
    }

    /// Atlassian account email — must match the Keychain item account.
    static var jiraAccountEmail: String {
        get { defaults.string(forKey: Key.jiraAccountEmail) ?? "" }
        set {
            defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Key.jiraAccountEmail)
            NotificationCenter.default.post(name: .dayCueJiraChanged, object: nil)
        }
    }

    /// Jira Cloud site base URL (not secret — stored in prefs, not Keychain).
    static var jiraSiteURL: String {
        get { defaults.string(forKey: Key.jiraSiteURL) ?? "" }
        set {
            var v = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            while v.hasSuffix("/") { v.removeLast() }
            defaults.set(v, forKey: Key.jiraSiteURL)
            NotificationCenter.default.post(name: .dayCueJiraChanged, object: nil)
        }
    }

    /// Limit JQL to `assignee = currentUser()`.
    static var jiraAssignedToMeOnly: Bool {
        get {
            if defaults.object(forKey: Key.jiraAssignedToMeOnly) == nil { return true }
            return defaults.bool(forKey: Key.jiraAssignedToMeOnly)
        }
        set {
            defaults.set(newValue, forKey: Key.jiraAssignedToMeOnly)
            NotificationCenter.default.post(name: .dayCueJiraChanged, object: nil)
        }
    }

    static var jiraMaxIssues: Int {
        get {
            let v = defaults.object(forKey: Key.jiraMaxIssues) as? Int
            return v ?? 12
        }
        set {
            defaults.set(max(3, min(30, newValue)), forKey: Key.jiraMaxIssues)
            NotificationCenter.default.post(name: .dayCueJiraChanged, object: nil)
        }
    }

    /// Popover / floating UI visual theme. Missing or invalid → Native macOS.
    static var appearance: DayCueAppearance {
        get {
            guard let raw = defaults.string(forKey: Key.appearance),
                  let value = DayCueAppearance(rawValue: raw) else {
                return .nativeMacOS
            }
            return value
        }
        set {
            defaults.set(newValue.rawValue, forKey: Key.appearance)
            NotificationCenter.default.post(name: .dayCueAppearanceChanged, object: newValue)
        }
    }
}
