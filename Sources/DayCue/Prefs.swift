import Foundation

enum Prefs {
    private static let defaults = UserDefaults.standard

    private enum Key {
        static let cueMinutes = "cueMinutesBefore"
        static let panelX = "countdownPanelX"
        static let panelY = "countdownPanelY"
        static let launchAtLogin = "launchAtLogin"
    }

    /// Minutes before a meeting when the floating cue appears.
    static var cueMinutesBefore: Int {
        get {
            let v = defaults.object(forKey: Key.cueMinutes) as? Int
            return v ?? 5
        }
        set { defaults.set(max(1, min(60, newValue)), forKey: Key.cueMinutes) }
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
}
