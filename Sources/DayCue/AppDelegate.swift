import AppKit
import SwiftUI
import EventKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem!
    private let store = CalendarStore()
    private let popover = NSPopover()
    private let countdown = CountdownPanelController()
    private let preferences = PreferencesWindowController()
    private var outsideClickMonitor: Any?
    private var localClickMonitor: Any?
    private var cueTimer: Timer?
    /// Meeting already alerted this run, so the 1s tick does not replay the sound.
    private var alertedMeetingID: String?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(handleStatusBarClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            applyMenuBarIcon()
            button.toolTip = "DayCue"
        }

        NotificationCenter.default.addObserver(
            forName: .dayCueMenuBarIconChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.applyMenuBarIcon()
        }

        setupPopover()
        store.start()

        cueTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.tickCue()
        }
        // First cue pass after store may have loaded.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.tickCue()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        store.stop()
        cueTimer?.invalidate()
        countdown.hide()
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        if let localClickMonitor { NSEvent.removeMonitor(localClickMonitor) }
    }

    private func setupPopover() {
        popover.behavior = .transient
        popover.delegate = self
        popover.contentSize = NSSize(width: Theme.popoverWidth, height: 120)
        popover.animates = true

        let root = PopoverView(
            store: store,
            onPreferences: { [weak self] in
                guard let self else { return }
                self.popover.performClose(nil)
                self.preferences.show(store: self.store)
            },
            onQuit: {
                NSApp.terminate(nil)
            },
            onResize: { [weak self] size in
                guard let self else { return }
                if abs(self.popover.contentSize.height - size.height) > 0.5
                    || abs(self.popover.contentSize.width - size.width) > 0.5 {
                    self.popover.contentSize = size
                }
            }
        )
        popover.contentViewController = NSHostingController(rootView: root)

        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            guard let self, self.popover.isShown else { return }
            self.popover.performClose(nil)
        }

        localClickMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            if let self,
               self.popover.isShown,
               let clicked = event.window,
               clicked !== self.popover.contentViewController?.view.window,
               clicked !== self.statusItem.button?.window,
               clicked.level.rawValue < NSWindow.Level.popUpMenu.rawValue,
               NSApp.modalWindow == nil {
                self.popover.performClose(nil)
            }
            return event
        }
    }

    @objc private func handleStatusBarClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            togglePopover()
            return
        }
        if event.type == .rightMouseUp {
            showContextMenu()
            return
        }
        togglePopover()
    }

    private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            Task { await store.refresh() }
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    private func showContextMenu() {
        let menu = NSMenu()
        menu.addItem(withTitle: "Preferences…", action: #selector(openPreferences), keyEquivalent: ",")
        menu.addItem(withTitle: "Refresh", action: #selector(refreshNow), keyEquivalent: "r")
        menu.addItem(NSMenuItem.separator())
        menu.addItem(withTitle: "Quit DayCue", action: #selector(quitApp), keyEquivalent: "q")
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func openPreferences() {
        popover.performClose(nil)
        preferences.show(store: store)
    }

    private func applyMenuBarIcon() {
        guard let button = statusItem.button else { return }
        let image = MenuBarIcon.image()
        image.isTemplate = false
        button.image = image
    }

    @objc private func refreshNow() {
        Task { await store.refresh() }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    private func tickCue() {
        playAlertIfNeeded()
        guard Prefs.cueEnabled else {
            countdown.hide()
            updateStatusTooltip()
            return
        }
        countdown.update(
            meeting: store.nextCueMeeting,
            cueMinutes: Prefs.cueMinutesBefore
        )
        updateStatusTooltip()
    }

    private func playAlertIfNeeded() {
        guard Prefs.alertEnabled else { return }
        let now = Date()
        let lead = TimeInterval(Prefs.alertMinutesBefore * 60)
        guard let meeting = store.meetings.first(where: { meeting in
            guard !meeting.isAllDay, meeting.end > now else { return false }
            let trigger = meeting.start.addingTimeInterval(-lead)
            return now >= trigger && now < trigger.addingTimeInterval(30)
        }) else { return }
        guard alertedMeetingID != meeting.id else { return }
        alertedMeetingID = meeting.id
        Prefs.alertSound.play(times: Prefs.alertRepeatCount)
    }

    private func updateStatusTooltip() {
        if let next = store.meetings.first(where: { $0.end > Date() }) {
            let f = DateFormatter()
            f.timeStyle = .short
            statusItem.button?.toolTip = "\(next.title) · \(f.string(from: next.start))"
        } else {
            statusItem.button?.toolTip = "DayCue — no more meetings today"
        }
    }

    func popoverDidShow(_ notification: Notification) {
        NSApp.activate(ignoringOtherApps: true)
    }
}
