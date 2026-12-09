import AppKit
import SwiftUI
import EventKit
import Combine

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem!
    private let store = CalendarStore()
    private let jiraStore = JiraStore()
    private let popover = NSPopover()
    private let countdown = CountdownPanelController()
    private let floatingTimeline = FloatingTimelinePanelController()
    private let preferences = PreferencesWindowController()
    private let jiraHoverBridge = JiraHoverBridge()
    private let jiraTooltip = JiraTooltipController()
    private var outsideClickMonitor: Any?
    private var localClickMonitor: Any?
    private var cueTimer: Timer?
    /// Slow pulse of the white menu bar glyph (cue flash and/or in-meeting pulse).
    private var flashTimer: Timer?
    /// Radians phase for a sine pulse.
    private var flashPhase: Double = 0
    /// Meeting already alerted this run, so the 1s tick does not replay the sound.
    private var alertedMeetingID: String?
    private var cancellables = Set<AnyCancellable>()

    /// Full pulse cycle length (cue white↔tint, or in-meeting yellow↔green).
    private let flashPulsePeriod: TimeInterval = 2.2
    private let flashTickInterval: TimeInterval = 1.0 / 20.0

    private enum MenuBarIconEffect {
        case none
        /// White ↔ orange (cue up, not started) or white ↔ red (cue up, started; no in-meeting pulse).
        case cueFlash(peak: NSColor)
        /// Yellow ↔ green while a timed meeting is in progress.
        case inMeetingPulse
    }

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
            self?.syncMenuBarFlash()
        }

        countdown.onCuePresentationChanged = { [weak self] in
            self?.syncMenuBarFlash()
        }

        NotificationCenter.default.addObserver(
            forName: .dayCueFloatingTimelineChanged,
            object: nil,
            queue: .main
        ) { [weak self] note in
            if (note.object as? String) == "reposition" {
                self?.floatingTimeline.repositionToDefault()
            }
            self?.syncFloatingTimeline()
        }

        NotificationCenter.default.addObserver(
            forName: .dayCueCalendarsChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.syncFloatingTimeline()
        }

        NotificationCenter.default.addObserver(
            forName: .dayCueJiraChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { await self?.jiraStore.refresh() }
        }

        setupPopover()
        store.start()
        jiraStore.start()

        // Push new / rescheduled meetings to the floating strip as soon as the store refreshes.
        store.$meetings
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.syncFloatingTimeline()
            }
            .store(in: &cancellables)

        let cue = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            self?.tickCue()
        }
        RunLoop.main.add(cue, forMode: .common)
        cueTimer = cue
        // First cue pass after store may have loaded.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.tickCue()
        }

        // `DayCue.app/Contents/MacOS/DayCue --open-preferences` (screenshots / debugging).
        if CommandLine.arguments.contains("--open-preferences") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                guard let self else { return }
                self.preferences.show(store: self.store, jiraStore: self.jiraStore)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        store.stop()
        jiraStore.stop()
        cueTimer?.invalidate()
        flashTimer?.invalidate()
        countdown.hide()
        floatingTimeline.hide()
        jiraTooltip.hide()
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        if let localClickMonitor { NSEvent.removeMonitor(localClickMonitor) }
    }

    private func setupPopover() {
        popover.behavior = .transient
        popover.delegate = self
        popover.contentSize = NSSize(width: Theme.popoverWidth, height: 120)
        popover.animates = true

        jiraTooltip.attach(
            bridge: jiraHoverBridge,
            popoverContentScreenRect: { [weak self] in
                guard let view = self?.popover.contentViewController?.view,
                      let window = view.window else { return nil }
                // Use content bounds, not the popover window frame (that includes empty chrome).
                let inWindow = view.convert(view.bounds, to: nil)
                return window.convertToScreen(inWindow)
            },
            // Keep NSPopover from auto-closing while the external tooltip is in use.
            // Outside-click monitors still dismiss both (they ignore this flag).
            holdPopover: { [weak self] in
                self?.popover.behavior = .applicationDefined
            },
            releasePopover: { [weak self] in
                self?.popover.behavior = .transient
            }
        )

        let root = PopoverView(
            store: store,
            jiraStore: jiraStore,
            jiraHoverBridge: jiraHoverBridge,
            onHoldPopover: { [weak self] in
                self?.jiraTooltip.hide()
                self?.popover.behavior = .applicationDefined
            },
            onReleasePopover: { [weak self] in
                self?.popover.behavior = .transient
            },
            onPreferences: { [weak self] in
                guard let self else { return }
                self.closePopoverAndTooltip()
                self.preferences.show(store: self.store, jiraStore: self.jiraStore)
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

        // Menu bar apps often stay "active" enough that NSPopover.transient will not
        // auto-dismiss on desktop clicks — always tear down on outside mouse-downs.
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            self?.closePopoverAndTooltip()
        }

        localClickMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] event in
            guard let self else { return event }
            guard self.popover.isShown || self.jiraTooltip.panelWindow?.isVisible == true else {
                return event
            }
            // Alerts (transition errors, etc.) — leave UI alone until dismissed.
            if NSApp.modalWindow != nil { return event }

            let popoverWindow = self.popover.contentViewController?.view.window
            let statusWindow = self.statusItem.button?.window
            let tooltipWindow = self.jiraTooltip.panelWindow
            if let clicked = event.window {
                if clicked === popoverWindow
                    || clicked === statusWindow
                    || clicked === tooltipWindow {
                    return event
                }
                // Status-change form is a floating panel — keep it usable.
                if clicked.level == .floating, clicked.title.contains("→") {
                    return event
                }
            }
            self.closePopoverAndTooltip()
            return event
        }
    }

    /// Close the menu + Jira hover card. Safe to call when neither is shown.
    private func closePopoverAndTooltip() {
        let tooltipVisible = jiraTooltip.panelWindow?.isVisible == true
        guard popover.isShown || tooltipVisible else { return }
        jiraTooltip.hide()
        popover.behavior = .transient
        if popover.isShown {
            popover.performClose(nil)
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
            closePopoverAndTooltip()
        } else {
            // Day browser is ephemeral — always reopen on today.
            Task {
                await store.resetViewedDayToToday()
                await store.refresh()
                await jiraStore.refresh()
            }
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
        closePopoverAndTooltip()
        preferences.show(store: store, jiraStore: jiraStore)
    }

    private func applyMenuBarIcon() {
        guard let button = statusItem.button else { return }
        var image = MenuBarIcon.image()
        let amount = (sin(flashPhase) + 1) * 0.5
        switch menuBarIconEffect {
        case .none:
            break
        case .cueFlash(let peak):
            // Ease white ↔ tint.
            let tint = Self.blend(NSColor.white, peak, amount: amount)
            image = MenuBarIcon.recolored(image, as: tint)
        case .inMeetingPulse:
            // Ease yellow ↔ green for the whole in-progress meeting.
            let tint = Self.blend(Theme.nsPulseYellow, Theme.nsPulseGreen, amount: amount)
            image = MenuBarIcon.recolored(image, as: tint)
        }
        image.isTemplate = false
        button.image = image
    }

    private var hasMeetingInProgress: Bool {
        let now = Date()
        return store.meetings.contains {
            !$0.isAllDay
                && $0.start <= now
                && $0.end > now
                && Prefs.isCalendarAlertEnabled($0.calendarID)
        }
    }

    private var menuBarIconEffect: MenuBarIconEffect {
        guard Prefs.menuBarIconWhite else { return .none }

        // Cue flash owns the icon whenever the always-on-top cue is showing.
        if Prefs.menuBarIconFlashCue, countdown.isVisible {
            let peak = countdown.meetingHasStarted ? Theme.nsFlashRed : Theme.nsFlashOrange
            return .cueFlash(peak: peak)
        }

        // Yellow ↔ green only while a meeting is on and the cue is closed.
        if Prefs.menuBarIconFlashInMeeting, !countdown.isVisible, hasMeetingInProgress {
            return .inMeetingPulse
        }

        return .none
    }

    private var shouldAnimateMenuBarIcon: Bool {
        if case .none = menuBarIconEffect { return false }
        return true
    }

    private func syncMenuBarFlash() {
        if shouldAnimateMenuBarIcon {
            if flashTimer == nil {
                flashPhase = -.pi / 2
                applyMenuBarIcon()
                flashTimer = Timer.scheduledTimer(withTimeInterval: flashTickInterval, repeats: true) { [weak self] _ in
                    guard let self else { return }
                    if self.shouldAnimateMenuBarIcon {
                        self.flashPhase += (2 * .pi) * (self.flashTickInterval / self.flashPulsePeriod)
                        if self.flashPhase > 2 * .pi {
                            self.flashPhase -= 2 * .pi
                        }
                        self.applyMenuBarIcon()
                    } else {
                        self.syncMenuBarFlash()
                    }
                }
            } else {
                applyMenuBarIcon()
            }
        } else {
            flashTimer?.invalidate()
            flashTimer = nil
            flashPhase = 0
            applyMenuBarIcon()
        }
    }

    private static func blend(_ a: NSColor, _ b: NSColor, amount: Double) -> NSColor {
        let t = CGFloat(min(1, max(0, amount)))
        let c1 = a.usingColorSpace(.deviceRGB) ?? a
        let c2 = b.usingColorSpace(.deviceRGB) ?? b
        return NSColor(
            calibratedRed: c1.redComponent + (c2.redComponent - c1.redComponent) * t,
            green: c1.greenComponent + (c2.greenComponent - c1.greenComponent) * t,
            blue: c1.blueComponent + (c2.blueComponent - c1.blueComponent) * t,
            alpha: 1
        )
    }

    @objc private func refreshNow() {
        Task {
            await store.refresh()
            await jiraStore.refresh()
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    private func tickCue() {
        playAlertIfNeeded()
        syncFloatingTimeline()
        guard Prefs.cueEnabled else {
            countdown.hide()
            syncMenuBarFlash()
            updateStatusTooltip()
            return
        }
        countdown.update(
            meeting: store.nextCueMeeting,
            cueMinutes: Prefs.cueMinutesBefore
        )
        syncMenuBarFlash()
        updateStatusTooltip()
    }

    private func syncFloatingTimeline() {
        // Always today’s meetings — independent of the popover day browser.
        // Drop anything that does not intersect local today (defensive vs EventKit extras).
        let cal = Calendar.current
        let dayStart = cal.startOfDay(for: Date())
        guard let dayEnd = cal.date(byAdding: .day, value: 1, to: dayStart) else {
            floatingTimeline.sync(meetings: [])
            return
        }
        let todays = store.meetings.filter { $0.start < dayEnd && $0.end > dayStart }
        floatingTimeline.sync(meetings: todays)
    }

    private func playAlertIfNeeded() {
        guard Prefs.alertEnabled else { return }
        let now = Date()
        let lead = TimeInterval(Prefs.alertMinutesBefore * 60)
        guard let meeting = store.meetings.first(where: { meeting in
            guard !meeting.isAllDay,
                  meeting.end > now,
                  Prefs.isCalendarAlertEnabled(meeting.calendarID) else { return false }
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
        hardenPopoverBackground()
        Task { await store.resetViewedDayToToday() }
    }

    /// Match the Jira tooltip opacity — default NSPopover vibrancy is too see-through.
    private func hardenPopoverBackground() {
        guard let root = popover.contentViewController?.view else { return }
        var stack: [NSView] = [root]
        if let window = root.window, let content = window.contentView {
            stack.append(content)
            stack.append(contentsOf: content.subviews)
        }
        while let view = stack.popLast() {
            if let effect = view as? NSVisualEffectView {
                effect.material = .menu
                effect.blendingMode = .withinWindow
                effect.state = .active
                effect.isEmphasized = true
            }
            stack.append(contentsOf: view.subviews)
        }
    }

    func popoverDidClose(_ notification: Notification) {
        jiraTooltip.hide()
        Task { await store.resetViewedDayToToday() }
    }
}
