import AppKit
import SwiftUI

enum TooltipPlacement: Equatable {
    /// Tooltip left of the menu — caret on the right, pointing at the row.
    case leading
    /// Tooltip right of the menu — caret on the left.
    case trailing
    /// Tooltip above the menu — caret on the bottom.
    case top
    /// Tooltip below the menu — caret on the top.
    case bottom
}

typealias JiraTooltipPlacement = TooltipPlacement

/// Reports a SwiftUI view's frame in AppKit screen coordinates.
struct ScreenFrameReader: NSViewRepresentable {
    var enabled: Bool
    var onChange: (NSRect) -> Void

    func makeNSView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.enabled = enabled
        view.onChange = onChange
        return view
    }

    func updateNSView(_ nsView: ReaderView, context: Context) {
        let wasEnabled = nsView.enabled
        nsView.enabled = enabled
        nsView.onChange = onChange
        if enabled {
            nsView.scheduleReport(force: !wasEnabled)
        } else if wasEnabled {
            nsView.reset()
        }
    }

    final class ReaderView: NSView {
        var enabled = false
        var onChange: ((NSRect) -> Void)?
        private var lastReported: NSRect = .zero
        private var pending: DispatchWorkItem?
        private var forceNext = false

        override func layout() {
            super.layout()
            if enabled { scheduleReport(force: false) }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if enabled { scheduleReport(force: true) }
        }

        func reset() {
            pending?.cancel()
            pending = nil
            lastReported = .zero
            forceNext = false
        }

        func scheduleReport(force: Bool) {
            if force { forceNext = true }
            pending?.cancel()
            let work = DispatchWorkItem { [weak self] in
                self?.report()
            }
            pending = work
            DispatchQueue.main.async(execute: work)
        }

        func report() {
            guard enabled, let window, bounds.width > 1, bounds.height > 1 else { return }
            let inWindow = convert(bounds, to: nil)
            let screen = window.convertToScreen(inWindow)
            let force = forceNext
            forceNext = false
            if !force,
               abs(screen.midY - lastReported.midY) < 1,
               abs(screen.midX - lastReported.midX) < 1,
               abs(screen.height - lastReported.height) < 1 {
                return
            }
            lastReported = screen
            onChange?(screen)
        }
    }
}

enum BubbleMetrics {
    static let corner: CGFloat = 8
    static let caretDepth: CGFloat = 11
    static let caretHalf: CGFloat = 8
}

struct SpeechBubbleBackground: View {
    let placement: TooltipPlacement
    let caretFraction: CGFloat

    private var fill: Color {
        let p = Theme.palette
        return p.surface.opacity(min(0.96, p.surfaceTintOpacity + 0.06))
    }

    var body: some View {
        let body = BubbleBodyShape(placement: placement)
        let caret = BubbleCaretShape(placement: placement, caretFraction: caretFraction, closed: true)
        let caretEdges = BubbleCaretShape(placement: placement, caretFraction: caretFraction, closed: false)
        let p = Theme.palette
        ZStack {
            if p.usesMaterial {
                body.fill(.regularMaterial)
            }
            body.fill(fill)
            caret.fill(fill)
            caretEdges
                .stroke(p.panelBorder.opacity(1.2), lineWidth: 1.2)
            caretEdges
                .stroke(Color.white.opacity(p.prefersDark ? 0.22 : 0.55), lineWidth: 0.6)
            body
                .strokeBorder(p.panelBorder, lineWidth: 1)
                .shadow(color: .black.opacity(p.prefersDark ? 0.22 : 0.12), radius: 10, y: 4)
        }
        .preferredColorScheme(p.prefersDark ? .dark : .light)
    }
}

struct BubbleBodyShape: InsettableShape {
    var placement: TooltipPlacement
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> BubbleBodyShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard r.width > 4, r.height > 4 else { return Path() }
        var body = r
        switch placement {
        case .leading:
            body.size.width -= BubbleMetrics.caretDepth
        case .trailing:
            body.origin.x += BubbleMetrics.caretDepth
            body.size.width -= BubbleMetrics.caretDepth
        case .top:
            body.size.height -= BubbleMetrics.caretDepth
        case .bottom:
            body.origin.y += BubbleMetrics.caretDepth
            body.size.height -= BubbleMetrics.caretDepth
        }
        let radius = min(BubbleMetrics.corner, min(body.width, body.height) / 2)
        return Path(roundedRect: body, cornerRadius: radius)
    }
}

struct BubbleCaretShape: Shape {
    var placement: TooltipPlacement
    var caretFraction: CGFloat
    var closed: Bool = true

    func path(in rect: CGRect) -> Path {
        guard rect.width > 4, rect.height > 4 else { return Path() }

        var body = rect
        switch placement {
        case .leading:
            body.size.width -= BubbleMetrics.caretDepth
        case .trailing:
            body.origin.x += BubbleMetrics.caretDepth
            body.size.width -= BubbleMetrics.caretDepth
        case .top:
            body.size.height -= BubbleMetrics.caretDepth
        case .bottom:
            body.origin.y += BubbleMetrics.caretDepth
            body.size.height -= BubbleMetrics.caretDepth
        }

        let half = BubbleMetrics.caretHalf
        let frac = min(max(caretFraction, 0.12), 0.88)
        let tip: CGPoint
        let a: CGPoint
        let b: CGPoint

        switch placement {
        case .leading:
            let cy = body.minY + body.height * frac
            tip = CGPoint(x: rect.maxX, y: cy)
            a = CGPoint(x: body.maxX - 0.5, y: cy - half)
            b = CGPoint(x: body.maxX - 0.5, y: cy + half)
        case .trailing:
            let cy = body.minY + body.height * frac
            tip = CGPoint(x: rect.minX, y: cy)
            a = CGPoint(x: body.minX + 0.5, y: cy - half)
            b = CGPoint(x: body.minX + 0.5, y: cy + half)
        case .top:
            let cx = body.minX + body.width * frac
            tip = CGPoint(x: cx, y: rect.maxY)
            a = CGPoint(x: cx - half, y: body.maxY - 0.5)
            b = CGPoint(x: cx + half, y: body.maxY - 0.5)
        case .bottom:
            let cx = body.minX + body.width * frac
            tip = CGPoint(x: cx, y: rect.minY)
            a = CGPoint(x: cx - half, y: body.minY + 0.5)
            b = CGPoint(x: cx + half, y: body.minY + 0.5)
        }

        var path = Path()
        path.move(to: a)
        path.addLine(to: tip)
        path.addLine(to: b)
        if closed {
            path.closeSubpath()
        }
        return path
    }
}

enum TooltipLayout {
    struct Result {
        var origin: NSPoint
        var placement: TooltipPlacement
        var caretFraction: CGFloat
    }

    /// Prefer left of the popover; flip if that clips the screen. `targetY` is the
    /// screen Y the caret tip should hit (hovered row midY).
    static func frame(
        size: NSSize,
        anchor: NSRect?,
        targetY: CGFloat,
        mouse: NSPoint
    ) -> Result {
        let overlap: CGFloat = 3
        let screen = (anchor.flatMap { frame in
            NSScreen.screens.first { NSIntersectsRect($0.frame, frame) }
        })
            ?? NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })
            ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1400, height: 900)

        var placement: TooltipPlacement = .leading
        var x: CGFloat
        var y = targetY - size.height / 2

        if let anchor {
            let leftX = anchor.minX - size.width + overlap
            let rightX = anchor.maxX - overlap
            if leftX >= visible.minX + 4 {
                placement = .leading
                x = leftX
            } else if rightX + size.width <= visible.maxX - 4 {
                placement = .trailing
                x = rightX
            } else {
                x = min(max(anchor.midX - size.width / 2, visible.minX + 4),
                        visible.maxX - size.width - 4)
                let above = anchor.maxY - overlap
                let below = anchor.minY - size.height + overlap
                if above + size.height <= visible.maxY {
                    placement = .top
                    y = above
                } else {
                    placement = .bottom
                    y = max(below, visible.minY + 4)
                }
            }
        } else {
            x = mouse.x - size.width + overlap
            if x < visible.minX + 4 {
                placement = .trailing
                x = mouse.x - overlap
            } else {
                placement = .leading
            }
        }

        x = min(max(x, visible.minX + 4), visible.maxX - size.width - 4)
        y = min(max(y, visible.minY + 4), visible.maxY - size.height - 4)

        let adjustedCaret: CGFloat
        switch placement {
        case .leading, .trailing:
            let fromTop = 1 - ((targetY - y) / max(size.height, 1))
            let caret = min(max(fromTop, 0.12), 0.88)
            let tipFromBottom = size.height * (1 - caret)
            let aimedY = targetY - tipFromBottom
            y = min(max(aimedY, visible.minY + 4), visible.maxY - size.height - 4)
            adjustedCaret = caret
        case .top, .bottom:
            let fromLeading = ((anchor?.midX ?? mouse.x) - x) / max(size.width, 1)
            adjustedCaret = min(max(fromLeading, 0.12), 0.88)
        }

        return Result(
            origin: NSPoint(x: x, y: y),
            placement: placement,
            caretFraction: adjustedCaret
        )
    }
}
