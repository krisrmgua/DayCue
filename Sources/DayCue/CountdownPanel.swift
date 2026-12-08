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
    /// Meeting IDs the user dismissed with the X for this run / until that meeting ends.
    private var dismissedIDs: Set<String> = []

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
        currentMeetingEnd = meeting.end
        let remaining = max(0, secondsUntil)
        let elapsed = max(0, now.timeIntervalSince(meeting.start))
        let inProgress = meeting.start <= now
        // SwiftUI shows the arrow glyph; AppKit button sits on top and handles the click.
        hosting?.rootView = CountdownView(
            title: meeting.title,
            remainingSeconds: remaining,
            elapsedSeconds: elapsed,
            inProgress: inProgress,
            hasJoinLink: meeting.joinURL != nil
        )
        openButton?.isHidden = meeting.joinURL == nil

        if currentMeetingID != meeting.id {
            currentMeetingID = meeting.id
            positionPanel()
        }

        panel?.orderFrontRegardless()
        ensureEndWatcher()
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
        }
        endWatcher?.invalidate()
        endWatcher = nil
        panel?.orderOut(nil)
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
        NSWorkspace.shared.open(url)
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
        let host = NSHostingView(rootView: view)
        host.translatesAutoresizingMaskIntoConstraints = false

        let container = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 52))
        container.wantsLayer = true
        container.addSubview(host)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            host.topAnchor.constraint(equalTo: container.topAnchor),
            host.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])

        // AppKit buttons — reliable on nonactivating floating panels (SwiftUI often misses clicks).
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
        p.isMovableByWindowBackground = true
        p.becomesKeyOnlyIfNeeded = true
        p.contentView = container
        p.delegate = PanelDelegate.shared

        hosting = host
        openButton = open
        closeButton = close
        panel = p

        NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification,
            object: p,
            queue: .main
        ) { [weak self] note in
            guard let win = note.object as? NSWindow else { return }
            Prefs.countdownOrigin = win.frame.origin
            self?.panel = win as? NSPanel
        }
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
        .help(hasJoinLink ? "Click the arrow to join" : "No Zoom link for this meeting")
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
