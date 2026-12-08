import AppKit
import SwiftUI

/// Tiny always-on-top cue under the menu bar: meeting name + time until start.
final class CountdownPanelController {
    private var panel: NSPanel?
    private var hosting: NSHostingView<CountdownView>?
    private var openButton: NSButton?
    private var closeButton: NSButton?
    private var endWatcher: Timer?
    private var currentMeetingID: String?
    private var currentMeetingEnd: Date?
    private var currentJoinURL: URL?
    /// Original https Zoom link when `currentJoinURL` is a `zoommtg://` deep link.
    private var currentHttpsFallback: URL?
    /// Meeting IDs the user dismissed with the X for this run / until that meeting ends.
    private var dismissedIDs: Set<String> = []

    /// True while the floating cue is on screen (not dismissed / hidden).
    private(set) var isVisible = false
    /// True when the shown cue’s meeting has already started.
    private(set) var meetingHasStarted = false
    /// Fired when visibility or started-state changes (menu bar flash sync).
    var onCuePresentationChanged: (() -> Void)?

    func update(meeting: Meeting?, cueMinutes: Int) {
        if closeIfPastEnd() {
            // Fall through so a later meeting can still cue if it's in window.
        }

        guard let meeting else {
            hide(clearCurrent: true)
            return
        }

        let now = Date()

        dismissedIDs = Set(dismissedIDs.filter { id in
            id != meeting.id || meeting.end > now
        })
        if meeting.end <= now {
            dismissedIDs.remove(meeting.id)
            if currentMeetingID == meeting.id {
                hide(clearCurrent: true)
            }
            return
        }

        if dismissedIDs.contains(meeting.id) {
            hide(clearCurrent: false)
            return
        }

        let secondsUntil = meeting.start.timeIntervalSince(now)
        let showEarly = secondsUntil <= Double(cueMinutes * 60) && meeting.end > now
        guard showEarly else {
            hide(clearCurrent: true)
            return
        }

        if panel == nil {
            createPanel()
        }

        currentJoinURL = meeting.openURL
        if let join = meeting.joinURL {
            currentHttpsFallback = JoinLinkFinder.httpsFallback(from: join)
                ?? ((join.scheme?.lowercased() == "https" || join.scheme?.lowercased() == "http") ? join : nil)
        } else {
            currentHttpsFallback = nil
        }
        currentMeetingEnd = meeting.end
        let remaining = max(0, secondsUntil)
        let elapsed = max(0, now.timeIntervalSince(meeting.start))
        let inProgress = meeting.start <= now
        // SwiftUI shows the arrow glyph; AppKit handles the real click (full card + arrow).
        hosting?.rootView = CountdownView(
            title: meeting.title,
            remainingSeconds: remaining,
            elapsedSeconds: elapsed,
            inProgress: inProgress,
            hasJoinLink: meeting.joinURL != nil
        )
        openButton?.isHidden = meeting.joinURL == nil
        openButton?.isEnabled = meeting.joinURL != nil

        if currentMeetingID != meeting.id {
            currentMeetingID = meeting.id
            positionPanel()
        }

        panel?.orderFrontRegardless()
        ensureEndWatcher()
        setPresentation(visible: true, started: inProgress)
    }

    @discardableResult
    private func closeIfPastEnd() -> Bool {
        guard let end = currentMeetingEnd, Date() >= end else { return false }
        hide(clearCurrent: true)
        return true
    }

    func hide(clearCurrent: Bool = true) {
        if clearCurrent {
            currentMeetingID = nil
            currentMeetingEnd = nil
            currentJoinURL = nil
            currentHttpsFallback = nil
        }
        endWatcher?.invalidate()
        endWatcher = nil
        panel?.orderOut(nil)
        setPresentation(visible: false, started: false)
    }

    private func setPresentation(visible: Bool, started: Bool) {
        let changed = isVisible != visible || meetingHasStarted != started
        isVisible = visible
        meetingHasStarted = started
        if changed {
            onCuePresentationChanged?()
        }
    }

    private func dismissCurrent() {
        if let id = currentMeetingID {
            dismissedIDs.insert(id)
        }
        hide(clearCurrent: false)
        currentMeetingEnd = nil
    }

    @objc private func openJoin(_ sender: Any?) {
        guard let url = currentJoinURL else { return }
        MeetingOpener.open(url, httpsFallback: currentHttpsFallback)
    }

    @objc private func dismissClicked(_ sender: Any?) {
        dismissCurrent()
    }

    private func createPanel() {
        let view = CountdownView(
            title: "",
            remainingSeconds: 0,
            elapsedSeconds: 0,
            inProgress: false,
            hasJoinLink: false
        )
        let host = PassThroughHostingView(rootView: view)
        host.translatesAutoresizingMaskIntoConstraints = false

        // Click opens; drag moves. `isMovableByWindowBackground` ate clicks on the
        // title/body so it looked pressed but never opened Zoom.
        let container = CueCardView(frame: NSRect(x: 0, y: 0, width: 300, height: 52))
        container.wantsLayer = true
        container.onOpen = { [weak self] in self?.openJoin(nil) }
        container.onDragEnded = { origin in
            Prefs.countdownOrigin = origin
        }
        container.addSubview(host)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            host.topAnchor.constraint(equalTo: container.topAnchor),
            host.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])

        // Visible arrow button — also opens. Whole card click (CueCardView) opens too.
        let open = NSButton(frame: .zero)
        open.title = ""
        open.bezelStyle = .inline
        open.isBordered = false
        open.image = NSImage(systemSymbolName: "arrow.up.right.circle.fill", accessibilityDescription: "Open meeting")
        open.imageScaling = .scaleProportionallyUpOrDown
        open.contentTintColor = NSColor(calibratedRed: 0.16, green: 0.55, blue: 0.98, alpha: 1)
        open.target = PanelButtonTarget.shared
        open.action = #selector(PanelButtonTarget.openJoin(_:))
        open.toolTip = "Open meeting link"
        open.translatesAutoresizingMaskIntoConstraints = false
        open.isHidden = true
        container.addSubview(open)

        let close = NSButton(frame: .zero)
        close.title = ""
        close.bezelStyle = .inline
        close.isBordered = false
        close.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Dismiss")
        close.contentTintColor = NSColor.secondaryLabelColor
        close.target = PanelButtonTarget.shared
        close.action = #selector(PanelButtonTarget.dismiss(_:))
        close.toolTip = "Hide cue for this meeting"
        close.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(close)

        NSLayoutConstraint.activate([
            open.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -10),
            open.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            open.widthAnchor.constraint(equalToConstant: 28),
            open.heightAnchor.constraint(equalToConstant: 28),

            close.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -2),
            close.topAnchor.constraint(equalTo: container.topAnchor, constant: 1),
            close.widthAnchor.constraint(equalToConstant: 18),
            close.heightAnchor.constraint(equalToConstant: 18)
        ])

        PanelButtonTarget.shared.onOpen = { [weak self] in self?.openJoin(nil) }
        PanelButtonTarget.shared.onDismiss = { [weak self] in self?.dismissClicked(nil) }

        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 52),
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
        p.isMovableByWindowBackground = false
        p.becomesKeyOnlyIfNeeded = true
        p.contentView = container
        p.delegate = PanelDelegate.shared

        hosting = host
        openButton = open
        closeButton = close
        panel = p
    }

    private func positionPanel() {
        guard let panel else { return }
        if let saved = Prefs.countdownOrigin, isOnScreen(saved, size: panel.frame.size) {
            panel.setFrameOrigin(saved)
            return
        }
        guard let screen = NSScreen.main else { return }
        let visible = screen.visibleFrame
        let size = panel.frame.size
        let x = visible.midX - size.width / 2
        let y = visible.maxY - size.height - 6
        panel.setFrameOrigin(NSPoint(x: x, y: y))
        Prefs.countdownOrigin = panel.frame.origin
    }

    private func isOnScreen(_ origin: CGPoint, size: NSSize) -> Bool {
        let rect = NSRect(origin: origin, size: size)
        return NSScreen.screens.contains { $0.visibleFrame.intersects(rect) }
    }

    private func ensureEndWatcher() {
        guard endWatcher == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            self?.closeIfPastEnd()
        }
        RunLoop.main.add(timer, forMode: .common)
        endWatcher = timer
    }
}

private final class PanelDelegate: NSObject, NSWindowDelegate {
    static let shared = PanelDelegate()
}

private final class PanelButtonTarget: NSObject {
    static let shared = PanelButtonTarget()
    var onOpen: (() -> Void)?
    var onDismiss: (() -> Void)?

    @objc func openJoin(_ sender: Any?) { onOpen?() }
    @objc func dismiss(_ sender: Any?) { onDismiss?() }
}

/// Lets AppKit buttons / CueCardView receive clicks through the SwiftUI chrome.
private final class PassThroughHostingView<Content: View>: NSHostingView<Content> {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Click opens the meeting; drag moves the cue. Replaces `isMovableByWindowBackground`,
/// which swallowed body clicks (press feedback, no open).
private final class CueCardView: NSView {
    var onOpen: (() -> Void)?
    var onDragEnded: ((NSPoint) -> Void)?

    private var mouseDownPoint: NSPoint?
    private var dragging = false
    private let dragThreshold: CGFloat = 4

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        mouseDownPoint = event.locationInWindow
        dragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownPoint, let window else { return }
        let now = event.locationInWindow
        if !dragging {
            let dist = hypot(now.x - start.x, now.y - start.y)
            guard dist >= dragThreshold else { return }
            dragging = true
        }
        let screenPoint = window.convertPoint(toScreen: now)
        let origin = NSPoint(
            x: screenPoint.x - start.x,
            y: screenPoint.y - start.y
        )
        window.setFrameOrigin(origin)
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            mouseDownPoint = nil
            dragging = false
        }
        if dragging {
            if let window {
                onDragEnded?(window.frame.origin)
            }
            return
        }
        onOpen?()
    }
}

enum MeetingOpener {
    static func open(_ url: URL, httpsFallback: URL? = nil) {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.open(url, configuration: config) { app, error in
            if let error {
                NSLog("DayCue: open \(url.absoluteString) failed: \(error.localizedDescription)")
                if let httpsFallback {
                    NSWorkspace.shared.open(httpsFallback)
                }
                return
            }
            if app == nil, let httpsFallback, url.scheme?.lowercased() == "zoommtg" {
                // No handler claimed the deep link — open the https join/start page.
                NSWorkspace.shared.open(httpsFallback)
            }
        }
    }
}

struct CountdownView: View {
    let title: String
    let remainingSeconds: TimeInterval
    let elapsedSeconds: TimeInterval
    let inProgress: Bool
    let hasJoinLink: Bool

    private let cardWidth: CGFloat = 300
    private let cardHeight: CGFloat = 52
    private let corner: CGFloat = 10

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: inProgress ? "video.fill" : "clock.fill")
                .foregroundStyle(inProgress ? Color.red.opacity(0.9) : Theme.accent)
                .font(.system(size: 13, weight: .semibold))

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.trailing, hasJoinLink ? 36 : 18)
                Group {
                    if inProgress {
                        HStack(spacing: 0) {
                            Text("Meeting started · ")
                                .foregroundStyle(Color.red.opacity(0.85))
                            Text(formatDuration(elapsedSeconds))
                                .foregroundStyle(Theme.neonOrange)
                                .monospacedDigit()
                        }
                        .font(.system(size: 11, weight: .medium))
                    } else {
                        Text(subtitle)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.muted)
                            .monospacedDigit()
                    }
                }
            }

            Spacer(minLength: 4)

            if hasJoinLink {
                // Visual arrow only — real click target is the AppKit button above it.
                Image(systemName: "arrow.up.right.circle.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, Theme.zoomBlue)
                    .font(.system(size: 22))
                    .frame(width: 28, height: 28)
                    .opacity(0.95)
            } else {
                Text("No Zoom link")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.muted)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Color.primary.opacity(0.08))
                    )
                    .help("No Zoom / Meet link found in this calendar event")
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, hasJoinLink ? 8 : 10)
        .padding(.vertical, 8)
        .frame(width: cardWidth, height: cardHeight)
        .background(
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(.ultraThinMaterial)
        )
        .overlay { borderOverlay }
        .shadow(color: inProgress ? Color.red.opacity(0.35) : .clear, radius: inProgress ? 8 : 0)
        .padding(2)
        .help(hasJoinLink ? "Click to open meeting · drag to move" : "No Zoom link for this meeting")
    }

    @ViewBuilder
    private var borderOverlay: some View {
        if inProgress {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: false)) { context in
                let turns = context.date.timeIntervalSinceReferenceDate * 0.55
                let degrees = turns.truncatingRemainder(dividingBy: 1) * 360
                let pulse = 0.55 + 0.35 * abs(sin(context.date.timeIntervalSinceReferenceDate * 2.4))

                ZStack {
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .strokeBorder(Color.red.opacity(0.25 * pulse), lineWidth: 2.5)
                        .blur(radius: 1.5)

                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .strokeBorder(
                            AngularGradient(
                                stops: [
                                    .init(color: .red.opacity(0.05), location: 0.00),
                                    .init(color: .red.opacity(0.15), location: 0.35),
                                    .init(color: Color(red: 1, green: 0.25, blue: 0.2), location: 0.48),
                                    .init(color: .orange.opacity(0.95), location: 0.52),
                                    .init(color: .red.opacity(0.15), location: 0.65),
                                    .init(color: .red.opacity(0.05), location: 1.00)
                                ],
                                center: .center,
                                angle: .degrees(degrees)
                            ),
                            lineWidth: 2.5
                        )
                        .shadow(color: Color.red.opacity(0.55 * pulse), radius: 4)
                }
            }
        } else {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        }
    }

    private var subtitle: String {
        let s = Int(remainingSeconds.rounded())
        let m = s / 60
        let sec = s % 60
        if m >= 60 {
            let h = m / 60
            let rm = m % 60
            return "in \(h)h \(rm)m"
        }
        if m > 0 {
            return String(format: "in %d:%02d", m, sec)
        }
        return "in \(sec)s"
    }

    private func formatDuration(_ interval: TimeInterval) -> String {
        let s = max(0, Int(interval.rounded()))
        let h = s / 3600
        let m = (s % 3600) / 60
        let sec = s % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, sec)
        }
        return String(format: "%d:%02d", m, sec)
    }
}
