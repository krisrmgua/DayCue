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
    static let brandCoral = neonOrange
    static let brandAmber = neonYellow
    static let brandTeal = neonTeal
    static let muted = Color.secondary
    static let card = Color(nsColor: .controlBackgroundColor)
    static let popoverWidth: CGFloat = 380

    static var nsNeonBlue: NSColor { NSColor(calibratedRed: 0.00, green: 0.48, blue: 1.00, alpha: 1) }
    static var nsNeonTeal: NSColor { NSColor(calibratedRed: 0.00, green: 0.90, blue: 0.74, alpha: 1) }
}
