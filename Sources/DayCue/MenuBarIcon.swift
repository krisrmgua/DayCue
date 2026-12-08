import AppKit
import SwiftUI

extension Notification.Name {
    static let dayCueMenuBarIconChanged = Notification.Name("dayCueMenuBarIconChanged")
    static let dayCueCalendarsChanged = Notification.Name("dayCueCalendarsChanged")
}

enum MenuBarIconChoice: String, CaseIterable, Identifiable {
    case lensClock = "lens_clock"
    case calendarVideo = "calendar_video"
    case speechClock = "speech_clock"
    case pinVideo = "pin_video"
    case peopleClock = "people_clock"
    case calendarPlay = "calendar_play"
    case lampCalendar = "lamp_calendar"
    case aperture = "aperture"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .lensClock: return "Lens + clock"
        case .calendarVideo: return "Calendar + video"
        case .speechClock: return "Speech + clock"
        case .pinVideo: return "Pin + video"
        case .peopleClock: return "People + clock"
        case .calendarPlay: return "Calendar + play"
        case .lampCalendar: return "Lamp + calendar"
        case .aperture: return "Aperture"
        }
    }

    static var `default`: MenuBarIconChoice { .calendarPlay }
}

enum MenuBarIcon {
    /// Colored menubar glyph for the selected preference (not a template).
    static func image(choice: MenuBarIconChoice = Prefs.menuBarIcon) -> NSImage {
        if let bundled = loadMenubarImage(named: choice.rawValue) {
            return bundled
        }
        return fallbackImage()
    }

    static func previewImage(choice: MenuBarIconChoice) -> NSImage? {
        loadPreview(named: "\(choice.rawValue)_preview")
            ?? loadMenubarImage(named: choice.rawValue)
    }

    private static func resourceDirectory() -> String? {
        let bundle = Bundle.main
        if let path = bundle.resourcePath {
            let dir = (path as NSString).appendingPathComponent("MenuBarIcons")
            if FileManager.default.fileExists(atPath: dir) { return dir }
        }
        let nested = bundle.bundlePath + "/Contents/Resources/MenuBarIcons"
        if FileManager.default.fileExists(atPath: nested) { return nested }
        return nil
    }

    private static func loadMenubarImage(named name: String) -> NSImage? {
        guard let dir = resourceDirectory() else { return nil }
        let img = NSImage()
        var added = false
        for (scale, suffix) in [(1, ""), (2, "@2x"), (3, "@3x")] {
            let file = "\(dir)/\(name)\(suffix).png"
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: file)),
                  let rep = NSBitmapImageRep(data: data) else { continue }
            rep.size = NSSize(
                width: CGFloat(rep.pixelsWide) / CGFloat(scale),
                height: CGFloat(rep.pixelsHigh) / CGFloat(scale)
            )
            img.addRepresentation(rep)
            added = true
        }
        guard added else { return nil }
        img.isTemplate = false
        img.size = NSSize(width: 18, height: 18)
        return img
    }

    private static func loadPreview(named name: String) -> NSImage? {
        guard let dir = resourceDirectory() else { return nil }
        let file = "\(dir)/\(name).png"
        guard let img = NSImage(contentsOfFile: file) else { return nil }
        img.isTemplate = false
        return img
    }

    private static func fallbackImage() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let inset = rect.insetBy(dx: 1, dy: 1)
            let path = CGPath(roundedRect: inset, cornerWidth: 3, cornerHeight: 3, transform: nil)
            let colors = [
                Theme.nsNeonBlue.cgColor,
                Theme.nsNeonTeal.cgColor
            ] as CFArray
            if let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: colors,
                locations: [0, 1]
            ) {
                ctx.saveGState()
                ctx.addPath(path)
                ctx.clip()
                ctx.drawLinearGradient(
                    gradient,
                    start: CGPoint(x: inset.minX, y: inset.maxY),
                    end: CGPoint(x: inset.maxX, y: inset.minY),
                    options: []
                )
                ctx.restoreGState()
            }
            return true
        }
        img.isTemplate = false
        return img
    }
}
