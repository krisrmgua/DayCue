import AppKit
import SwiftUI

extension Notification.Name {
    static let dayCueMenuBarIconChanged = Notification.Name("dayCueMenuBarIconChanged")
    static let dayCueCalendarsChanged = Notification.Name("dayCueCalendarsChanged")
    static let dayCueFloatingTimelineChanged = Notification.Name("dayCueFloatingTimelineChanged")
    static let dayCueJiraChanged = Notification.Name("dayCueJiraChanged")
    static let dayCueAppearanceChanged = Notification.Name("dayCueAppearanceChanged")
    /// object: `PreferencesPane.rawValue` — select that sidebar pane in Preferences.
    static let dayCueSelectPreferencesPane = Notification.Name("dayCueSelectPreferencesPane")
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
    case micCalendar = "mic_calendar"
    case bellClock = "bell_clock"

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
        case .micCalendar: return "Mic + calendar"
        case .bellClock: return "Bell + clock"
        }
    }

    static var `default`: MenuBarIconChoice { .peopleClock }
}

enum MenuBarIcon {
    /// Colored menubar glyph, or the drawn white set when that preference is on.
    static func image(choice: MenuBarIconChoice = Prefs.menuBarIcon, white: Bool? = nil) -> NSImage {
        let useWhite = white ?? Prefs.menuBarIconWhite
        if useWhite, let bundled = loadMenubarImage(named: "\(choice.rawValue)_white") {
            return bundled
        }
        if let bundled = loadMenubarImage(named: choice.rawValue) {
            return useWhite ? whitened(bundled) : bundled
        }
        let fallback = fallbackImage()
        return useWhite ? whitened(fallback) : fallback
    }

    static func previewImage(choice: MenuBarIconChoice, white: Bool = false) -> NSImage? {
        if white, let whitePreview = loadPreview(named: "\(choice.rawValue)_white_preview")
            ?? loadMenubarImage(named: "\(choice.rawValue)_white") {
            return whitePreview
        }
        guard let img = loadPreview(named: "\(choice.rawValue)_preview")
            ?? loadMenubarImage(named: choice.rawValue) else { return nil }
        return white ? whitened(img) : img
    }

    /// Black 55% rounded capsule behind the glyph — matches Repoes Sweep / Tickr menu-bar backdrop.
    static func withDarkBarBackground(_ glyph: NSImage) -> NSImage {
        let padX: CGFloat = 4
        let padY: CGFloat = 2
        let gw = max(glyph.size.width, 1)
        let gh = max(glyph.size.height, 1)
        let size = NSSize(width: gw + padX * 2, height: gh + padY * 2)
        let out = NSImage(size: size, flipped: false) { rect in
            let capsule = NSRect(x: 0.5, y: 0.5, width: rect.width - 1, height: rect.height - 1)
            let radius = min(5, capsule.height / 2)
            let path = NSBezierPath(roundedRect: capsule, xRadius: radius, yRadius: radius)
            NSColor.black.withAlphaComponent(0.55).setFill()
            path.fill()
            glyph.draw(
                in: NSRect(x: padX, y: padY, width: gw, height: gh),
                from: .zero,
                operation: .sourceOver,
                fraction: 1.0
            )
            return true
        }
        out.isTemplate = false
        return out
    }

    /// Recolor an opaque glyph (white set) to a solid tint, keeping alpha.
    static func recolored(_ source: NSImage, as color: NSColor) -> NSImage {
        let size = source.size
        guard size.width > 0, size.height > 0 else { return source }
        let out = NSImage(size: size, flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.saveGState()
            source.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0)
            ctx.setBlendMode(.sourceIn)
            ctx.setFillColor(color.cgColor)
            ctx.fill(rect)
            ctx.restoreGState()
            return true
        }
        out.isTemplate = false
        return out
    }

    /// Monochrome version that keeps internal shapes: luminance becomes
    /// white-to-light-gray instead of painting every opaque pixel pure white.
    static func whitened(_ source: NSImage) -> NSImage {
        let out = NSImage(size: source.size)
        let reps = source.representations.compactMap { $0 as? NSBitmapImageRep }
        let bitmaps = reps.isEmpty ? [renderedBitmap(from: source)].compactMap { $0 } : reps
        var added = false
        for rep in bitmaps {
            if let mono = monochromeRep(rep) {
                out.addRepresentation(mono)
                added = true
            }
        }
        guard added else { return source }
        out.isTemplate = false
        return out
    }

    private static func renderedBitmap(from source: NSImage) -> NSBitmapImageRep? {
        guard let tiff = source.tiffRepresentation else { return nil }
        return NSBitmapImageRep(data: tiff)
    }

    private static func monochromeRep(_ rep: NSBitmapImageRep) -> NSBitmapImageRep? {
        guard let cg = rep.cgImage else { return nil }
        let w = cg.width
        let h = cg.height
        let bytesPerRow = w * 4
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let data = ctx.data else { return nil }
        let px = data.bindMemory(to: UInt8.self, capacity: w * h * 4)
        for i in 0..<(w * h) {
            let o = i * 4
            let a = px[o + 3]
            if a == 0 { continue }
            let af = Float(a) / 255
            let r = min(1, Float(px[o]) / 255 / af)
            let g = min(1, Float(px[o + 1]) / 255 / af)
            let b = min(1, Float(px[o + 2]) / 255 / af)
            let lum = (0.2126 * r) + (0.7152 * g) + (0.0722 * b)
            // Lift shadows so outlines stay visible, leave bright parts white.
            let lifted = 0.38 + (0.62 * pow(min(max(lum, 0), 1), 0.8))
            let byte = UInt8(min(255, max(0, lifted * 255)))
            let pre = UInt8(min(255, Float(byte) * af))
            px[o] = pre
            px[o + 1] = pre
            px[o + 2] = pre
        }
        guard let outCG = ctx.makeImage() else { return nil }
        let outRep = NSBitmapImageRep(cgImage: outCG)
        outRep.size = rep.size
        return outRep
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
