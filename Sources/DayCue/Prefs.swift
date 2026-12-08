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
}
