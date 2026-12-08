import AppKit
import SwiftUI

/// Tiny always-on-top cue under the menu bar: meeting name + time until start.
final class CountdownPanelController {
    private var panel: NSPanel?
    private var hosting: NSHostingView<CountdownView>?
    private var endWatcher: Timer?
    private var currentMeetingID: String?
    private var currentMeetingEnd: Date?
    private var currentZoomURL: URL?
    /// Meeting IDs the user dismissed with the X for this run / until that meeting ends.
    private var dismissedIDs: Set<String> = []

    func update(meeting: Meeting?, cueMinutes: Int) {
        // Always drop the cue once the meeting being shown is over.
        if closeIfPastEnd() {
            // Fall through so a later meeting can still cue if it's in window.
        }

        guard let meeting else {
            hide(clearCurrent: true)
            return
        }

        let now = Date()

        // Drop dismissals for meetings that are over.
        dismissedIDs = Set(dismissedIDs.filter { id in
            id != meeting.id || meeting.end > now
        })
        if meeting.end <= now {
            dismissedIDs.remove(meeting.id)
            // Don't show a meeting that already ended.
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

        currentZoomURL = meeting.zoomURL
        currentMeetingEnd = meeting.end
        let remaining = max(0, secondsUntil)
        let inProgress = meeting.start <= now
        hosting?.rootView = CountdownView(
            title: meeting.title,
            remainingSeconds: remaining,
            inProgress: inProgress,
            hasZoom: meeting.zoomURL != nil,
            onDoubleClick: { [weak self] in
                self?.openZoom()
            },
            onDismiss: { [weak self] in
                self?.dismissCurrent()
            }
        )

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
            currentZoomURL = nil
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

    private func openZoom() {
        guard let url = currentZoomURL else { return }
        NSWorkspace.shared.open(url)
    }

    private func createPanel() {
        let view = CountdownView(
            title: "",
            remainingSeconds: 0,
            inProgress: false,
            hasZoom: false,
            onDoubleClick: {},
            onDismiss: {}
        )
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 280, height: 48)

        let p = NSPanel(
            contentRect: host.frame,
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
        p.contentView = host
        p.delegate = PanelDelegate.shared

        let doubleClick = NSClickGestureRecognizer(
            target: PanelClickTarget.shared,
            action: #selector(PanelClickTarget.handleDoubleClick(_:))
        )
        doubleClick.numberOfClicksRequired = 2
        doubleClick.delaysPrimaryMouseButtonEvents = false
        host.addGestureRecognizer(doubleClick)
        PanelClickTarget.shared.onDoubleClick = { [weak self] in
            self?.openZoom()
        }

        hosting = host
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

private final class PanelClickTarget: NSObject {
    static let shared = PanelClickTarget()
    var onDoubleClick: (() -> Void)?

    @objc func handleDoubleClick(_ sender: NSClickGestureRecognizer) {
        onDoubleClick?()
    }
}

struct CountdownView: View {
    let title: String
    let remainingSeconds: TimeInterval
    let inProgress: Bool
    let hasZoom: Bool
    let onDoubleClick: () -> Void
    let onDismiss: () -> Void

    private let cardWidth: CGFloat = 280
    private let cardHeight: CGFloat = 48
    private let corner: CGFloat = 10

    var body: some View {
        ZStack(alignment: .topTrailing) {
            HStack(spacing: 10) {
                Image(systemName: inProgress ? "video.fill" : "clock.fill")
                    .foregroundStyle(inProgress ? Color.red.opacity(0.9) : Theme.accent)
                    .font(.system(size: 13, weight: .semibold))

                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .padding(.trailing, 18)
                    Text(subtitle)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(inProgress ? Color.red.opacity(0.85) : Theme.muted)
                        .monospacedDigit()
                }
                Spacer(minLength: 0)
                if hasZoom {
                    Image(systemName: "arrow.up.right.circle")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.muted)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(width: cardWidth, height: cardHeight)
            .background(
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(.ultraThinMaterial)
            )
            .overlay { borderOverlay }
            .shadow(color: inProgress ? Color.red.opacity(0.35) : .clear, radius: inProgress ? 8 : 0)
            .padding(2)

            Button(action: onDismiss) {
                Image(systemName: "xmark.circle.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white.opacity(0.95), .gray.opacity(0.55))
                    .font(.system(size: 14))
            }
            .buttonStyle(.plain)
            .help("Hide cue for this meeting")
            .padding(.top, 4)
            .padding(.trailing, 6)
        }
        .help(hasZoom ? "Double-click to open Zoom" : "No Zoom link for this meeting")
        .onTapGesture(count: 2) {
            onDoubleClick()
        }
    }

    @ViewBuilder
    private var borderOverlay: some View {
        if inProgress {
            // Time-driven so it keeps spinning even when rootView is replaced each second.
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
        if inProgress { return "Meeting started" }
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
}
