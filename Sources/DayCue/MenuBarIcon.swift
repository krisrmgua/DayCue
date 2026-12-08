import AppKit

enum MenuBarIcon {
    /// Colorful DayCue glyph for the status item (not a template — keeps its colors).
    static func image() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)

            let inset = rect.insetBy(dx: 0.5, dy: 0.5)
            let path = CGPath(
                roundedRect: inset,
                cornerWidth: 4,
                cornerHeight: 4,
                transform: nil
            )

            // Coral → amber → teal gradient fill
            let colors = [
                NSColor(calibratedRed: 1.00, green: 0.42, blue: 0.38, alpha: 1).cgColor,
                NSColor(calibratedRed: 1.00, green: 0.68, blue: 0.22, alpha: 1).cgColor,
                NSColor(calibratedRed: 0.20, green: 0.72, blue: 0.78, alpha: 1).cgColor
            ] as CFArray
            if let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: colors,
                locations: [0, 0.5, 1]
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

            // Soft top shine
            ctx.setFillColor(NSColor.white.withAlphaComponent(0.22).cgColor)
            let shine = CGRect(
                x: inset.minX + 1,
                y: inset.midY,
                width: inset.width - 2,
                height: inset.height / 2 - 1
            )
            ctx.addPath(CGPath(roundedRect: shine, cornerWidth: 3, cornerHeight: 3, transform: nil))
            ctx.fillPath()

            // Calendar header bar
            ctx.setFillColor(NSColor.white.withAlphaComponent(0.92).cgColor)
            let header = CGRect(
                x: inset.minX + 2.5,
                y: inset.maxY - 5.5,
                width: inset.width - 5,
                height: 2.2
            )
            ctx.fill(header)

            // Two “rings”
            ctx.setFillColor(NSColor.white.withAlphaComponent(0.95).cgColor)
            ctx.fill(CGRect(x: inset.minX + 4.2, y: inset.maxY - 3.2, width: 1.4, height: 2.6))
            ctx.fill(CGRect(x: inset.maxX - 5.6, y: inset.maxY - 3.2, width: 1.4, height: 2.6))

            // Cue dot (meeting pulse)
            ctx.setFillColor(NSColor.white.cgColor)
            let dot = CGRect(
                x: inset.midX - 2.1,
                y: inset.minY + 3.2,
                width: 4.2,
                height: 4.2
            )
            ctx.fillEllipse(in: dot)

            return true
        }
        img.isTemplate = false
        img.size = size
        return img
    }
}
