import AppKit
import SwiftUI

/// Always-on-top floating day strip for today’s meetings.
final class FloatingTimelinePanelController: NSObject, NSWindowDelegate {
    private var panel: NSPanel?
    private var hosting: NSHostingView<FloatingTimelineCard>?
    private var tooltipPanel: NSPanel?
    private var tooltipHosting: NSHostingView<MeetingPillTooltip>?
    private var hoverBridge: FloatingTimelineHoverBridge?
    private var lastSignature = ""

    /// Local monitor so the strip stays draggable even though SwiftUI owns hit-testing.
    private var dragMonitor: Any?
    private var dragMouseDownPoint: NSPoint?
    private var isDraggingStrip = false
    private let dragThreshold: CGFloat = 4

    func sync(meetings: [Meeting]) {
        guard Prefs.floatingTimelineEnabled else {
            hide()
            return
        }

        // Include times + local day so reschedules / midnight rollover refresh the strip.
        let dayKey = ISO8601DateFormatter().string(from: Calendar.current.startOfDay(for: Date()))
        let signature = meetings.map {
            "\($0.id):\($0.start.timeIntervalSince1970)-\($0.end.timeIntervalSince1970):\($0.title)"
        }.joined(separator: "|")
            + "|\(Prefs.workdayStartHour)-\(Prefs.workdayEndHour)"
            + "|\(Prefs.showTimelineZoomIcon)"
            + "|compact-\(Int(Theme.floatingTimelineWidth))-noheader-tooltip-panel"
            + "|\(dayKey)"

        if panel == nil {
            createPanel(meetings: meetings)
            lastSignature = signature
            return
        }

        if signature != lastSignature {
            // Prefer in-place update so position stays put when a meeting moves off today.
            if let hosting, let hoverBridge {
                hosting.rootView = FloatingTimelineCard(meetings: meetings, hoverBridge: hoverBridge)
                resizeToFit()
                lastSignature = signature
            } else {
                hide()
                createPanel(meetings: meetings)
                lastSignature = signature
            }
            panel?.orderFrontRegardless()
            return
        }

        panel?.orderFrontRegardless()
    }

    func hide() {
        removeDragMonitor()
        hideTooltip()
        hoverBridge?.onChange = nil
        hoverBridge = nil
        panel?.orderOut(nil)
        panel?.delegate = nil
        panel = nil
        hosting = nil
        lastSignature = ""
    }

    /// Re-center under the menu bar (used after “Reset floating strip position”).
    func repositionToDefault() {
        Prefs.floatingTimelineOrigin = nil
        guard Prefs.floatingTimelineEnabled else { return }
        if panel == nil {
            return
        }
        positionPanel()
        repositionTooltipIfNeeded()
    }

    private func createPanel(meetings: [Meeting]) {
        let bridge = FloatingTimelineHoverBridge()
        bridge.onChange = { [weak self] meeting in
            self?.syncTooltip(meeting)
        }
        hoverBridge = bridge

        let card = FloatingTimelineCard(meetings: meetings, hoverBridge: bridge)
        let host = NSHostingView(rootView: card)

        let width = Theme.floatingTimelineWidth
        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: 100),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.hidesOnDeactivate = false
        // SwiftUI track `contentShape` + tap steals mouseDown, so background-move
        // never fires. Drag is handled by `installDragMonitor` instead.
        p.isMovableByWindowBackground = false
        p.becomesKeyOnlyIfNeeded = true
        p.contentView = host
        p.delegate = self

        hosting = host
        panel = p
        resizeToFit()
        positionPanel()
        installDragMonitor()
        p.orderFrontRegardless()
    }

    // MARK: - Drag (AppKit monitor)

    private func installDragMonitor() {
        removeDragMonitor()
        dragMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        ) { [weak self] event in
            self?.handleDragEvent(event) ?? event
        }
    }

    private func removeDragMonitor() {
        if let dragMonitor {
            NSEvent.removeMonitor(dragMonitor)
        }
        dragMonitor = nil
        dragMouseDownPoint = nil
        isDraggingStrip = false
    }

    private func handleDragEvent(_ event: NSEvent) -> NSEvent? {
        guard let panel, event.window == panel else { return event }

        switch event.type {
        case .leftMouseDown:
            dragMouseDownPoint = event.locationInWindow
            isDraggingStrip = false
            return event

        case .leftMouseDragged:
            guard let start = dragMouseDownPoint else { return event }
            let now = event.locationInWindow
            if !isDraggingStrip {
                let dist = hypot(now.x - start.x, now.y - start.y)
                guard dist >= dragThreshold else { return event }
                isDraggingStrip = true
            }
            let screenPoint = panel.convertPoint(toScreen: now)
            panel.setFrameOrigin(NSPoint(
                x: screenPoint.x - start.x,
                y: screenPoint.y - start.y
            ))
            // Swallow once dragging so SwiftUI doesn’t treat it as a tap/selection.
            return nil

        case .leftMouseUp:
            defer {
                dragMouseDownPoint = nil
                isDraggingStrip = false
            }
            if isDraggingStrip {
                Prefs.floatingTimelineOrigin = panel.frame.origin
                // Swallow mouseUp after a drag so pill onTapGesture does not fire.
                return nil
            }
            return event

        default:
            return event
        }
    }

    private func resizeToFit() {
        guard let panel, let hosting else { return }
        hosting.layoutSubtreeIfNeeded()
        var size = hosting.fittingSize
        if size.width < 10 || size.height < 10 {
            size = NSSize(width: Theme.floatingTimelineWidth, height: 100)
        }
        size.width = Theme.floatingTimelineWidth
        panel.setContentSize(size)
    }

    private func positionPanel() {
        guard let panel else { return }
        if let saved = Prefs.floatingTimelineOrigin, isOnScreen(saved, size: panel.frame.size) {
            panel.setFrameOrigin(saved)
            return
        }
        guard let screen = NSScreen.main else { return }
        let visible = screen.visibleFrame
        let size = panel.frame.size
        let x = visible.midX - size.width / 2
        let y = visible.maxY - size.height - 48
        panel.setFrameOrigin(NSPoint(x: x, y: y))
        Prefs.floatingTimelineOrigin = panel.frame.origin
    }

    private func isOnScreen(_ origin: CGPoint, size: NSSize) -> Bool {
        let rect = NSRect(origin: origin, size: size)
        return NSScreen.screens.contains { $0.visibleFrame.intersects(rect) }
    }

    func windowDidMove(_ notification: Notification) {
        guard let panel else { return }
        Prefs.floatingTimelineOrigin = panel.frame.origin
        repositionTooltipIfNeeded()
    }

    // MARK: - Tooltip panel (separate window so the strip stays flush to the top)

    private func syncTooltip(_ meeting: Meeting?) {
        guard let meeting else {
            hideTooltip()
            return
        }
        showTooltip(meeting)
    }

    private func showTooltip(_ meeting: Meeting) {
        let tip = MeetingPillTooltip(meeting: meeting)
        if let tooltipHosting {
            tooltipHosting.rootView = tip
        } else {
            let host = NSHostingView(rootView: tip)
            tooltipHosting = host

            let p = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 220, height: 80),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.level = .floating
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.hidesOnDeactivate = false
            p.ignoresMouseEvents = true
            p.becomesKeyOnlyIfNeeded = true
            p.contentView = host
            tooltipPanel = p
        }

        guard let tooltipPanel, let tooltipHosting, let panel else { return }
        tooltipHosting.layoutSubtreeIfNeeded()
        var size = tooltipHosting.fittingSize
        if size.width < 10 || size.height < 10 {
            size = NSSize(width: 220, height: 80)
        }
        tooltipPanel.setContentSize(size)
        positionTooltip(tooltipPanel, size: size, relativeTo: panel)
        tooltipPanel.orderFrontRegardless()
    }

    private func positionTooltip(_ tip: NSPanel, size: NSSize, relativeTo strip: NSPanel) {
        let stripFrame = strip.frame
        let gap: CGFloat = 6
        var x = stripFrame.midX - size.width / 2
        var y = stripFrame.maxY + gap

        if let screen = strip.screen ?? NSScreen.main {
            let visible = screen.visibleFrame
            // Prefer above; if that clips the menu bar / top, flip below the strip.
            if y + size.height > visible.maxY {
                y = stripFrame.minY - size.height - gap
            }
            x = min(max(x, visible.minX + 4), visible.maxX - size.width - 4)
            y = min(max(y, visible.minY + 4), visible.maxY - size.height - 4)
        }

        tip.setFrameOrigin(NSPoint(x: x, y: y))
    }

    private func repositionTooltipIfNeeded() {
        guard let tooltipPanel, let tooltipHosting, let panel, tooltipPanel.isVisible else { return }
        positionTooltip(tooltipPanel, size: tooltipHosting.fittingSize, relativeTo: panel)
    }

    private func hideTooltip() {
        tooltipPanel?.orderOut(nil)
        tooltipPanel = nil
        tooltipHosting = nil
    }
}

/// Bridges SwiftUI pill hover → AppKit tooltip panel.
final class FloatingTimelineHoverBridge {
    var onChange: ((Meeting?) -> Void)?
    var meeting: Meeting? {
        didSet {
            guard meeting != oldValue else { return }
            onChange?(meeting)
        }
    }
}

private struct FloatingTimelineCard: View {
    let meetings: [Meeting]
    let hoverBridge: FloatingTimelineHoverBridge

    /// Full border pulse cycle while a meeting is in progress (seconds).
    private let inMeetingPulsePeriod: TimeInterval = 2.8

    @State private var hoveredMeetingID: String?
    @AppStorage(Prefs.Key.workdayStart) private var workdayStartHour = 9
    @AppStorage(Prefs.Key.workdayEnd) private var workdayEndHour = 17

    var body: some View {
        DayTimeline(
            meetings: meetings,
            day: Date(),
            hoveredMeetingID: $hoveredMeetingID,
            startHour: workdayStartHour,
            endHour: workdayEndHour,
            compact: true,
            showsRichTooltips: true
        )
        .frame(width: Theme.floatingTimelineWidth)
        .background(
            ZStack {
                if Theme.palette.usesMaterial {
                    RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                        .fill(.regularMaterial)
                }
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .fill(Theme.palette.surface.opacity(Theme.palette.surfaceTintOpacity))
            }
        )
        .preferredColorScheme(Theme.prefersDark ? .dark : .light)
        .overlay { inMeetingBorder }
        .onChange(of: hoveredMeetingID) { id in
            hoverBridge.meeting = id.flatMap { mid in meetings.first(where: { $0.id == mid }) }
        }
    }

    /// Quiet border normally; slow gold pulse from meeting start until it ends.
    private var inMeetingBorder: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: false)) { context in
            let now = context.date
            let active = meetings.contains { meeting in
                !meeting.isAllDay
                    && meeting.start <= now
                    && meeting.end > now
                    && Prefs.isCalendarAlertEnabled(meeting.calendarID)
            }
            let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
            if active {
                let phase = now.timeIntervalSinceReferenceDate * (2 * Double.pi) / inMeetingPulsePeriod
                let amount = (sin(phase) + 1) * 0.5 // 0…1
                shape
                    .strokeBorder(
                        Theme.floatingInMeetingGold.opacity(0.30 + 0.70 * amount),
                        lineWidth: 1.25 + 0.75 * amount
                    )
                    .shadow(
                        color: Theme.floatingInMeetingGold.opacity(0.20 + 0.35 * amount),
                        radius: 2 + 3 * amount
                    )
            } else {
                shape
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
            }
        }
    }
}
