import AppKit
import SwiftUI

/// Tiny always-on-top cue under the menu bar: meeting name + time until start.
final class CountdownPanelController {
    private var panel: NSPanel?
    private var hosting: NSHostingView<CountdownView>?
    private var tickTimer: Timer?
    private var currentMeetingID: String?
    private var dragMonitor: Any?

    func update(meeting: Meeting?, cueMinutes: Int) {
        guard let meeting else {
            hide()
            return
        }

        let now = Date()
        let secondsUntil = meeting.start.timeIntervalSince(now)

        // Show from cue window until meeting ends (while in progress, show "now").
        let showEarly = secondsUntil <= Double(cueMinutes * 60) && meeting.end > now
        guard showEarly else {
            hide()
            return
        }

        if panel == nil {
            createPanel()
        }

        let remaining = max(0, secondsUntil)
        let inProgress = meeting.start <= now
        hosting?.rootView = CountdownView(
            title: meeting.title,
            remainingSeconds: remaining,
            inProgress: inProgress
        )

        if currentMeetingID != meeting.id {
            currentMeetingID = meeting.id
            positionPanel()
        }

        panel?.orderFrontRegardless()
        ensureTick()
    }

    func hide() {
        tickTimer?.invalidate()
        tickTimer = nil
        currentMeetingID = nil
        panel?.orderOut(nil)
    }

    private func createPanel() {
        let view = CountdownView(title: "", remainingSeconds: 0, inProgress: false)
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 260, height: 44)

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

        hosting = host
        panel = p

        // Persist position after drag.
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
        // Default: centered under menu bar on the main screen.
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

    private func ensureTick() {
        guard tickTimer == nil else { return }
        tickTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            // AppDelegate drives content; this keeps the panel alive visually if needed.
            _ = self
        }
    }
}

private final class PanelDelegate: NSObject, NSWindowDelegate {
    static let shared = PanelDelegate()
}

struct CountdownView: View {
    let title: String
    let remainingSeconds: TimeInterval
    let inProgress: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: inProgress ? "video.fill" : "clock.fill")
                .foregroundStyle(Theme.accent)
                .font(.system(size: 13, weight: .semibold))

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(subtitle)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.muted)
                    .monospacedDigit()
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(width: 260, height: 44)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                )
        )
        .padding(2)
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
