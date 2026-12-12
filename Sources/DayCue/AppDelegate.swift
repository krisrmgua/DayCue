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
    private let meetingHoverBridge = MeetingHoverBridge()
    private let meetingTooltip = MeetingTooltipController()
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

        // `DayCue.app/Contents/MacOS/DayCue --capture-docs [outdir]` — write README screenshots then quit.
        if DocsCapture.isEnabled {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in
                self?.runDocsCapture()
            }
        }
    }

    /// Opens the menu + tooltips, dumps PNGs into docs/screenshots (or --capture-docs path), then quits.
    private func runDocsCapture() {
        Task { @MainActor in
            // Snapshot real Jira prefs — capture uses placeholders only.
            let savedJiraEnabled = Prefs.jiraEnabled
            let savedJiraEmail = Prefs.jiraAccountEmail
            let savedJiraSite = Prefs.jiraSiteURL
            Prefs.jiraEnabled = true
            Prefs.jiraAccountEmail = "you@example.com"
            Prefs.jiraSiteURL = "https://your-site.atlassian.net"
            Prefs.appearance = .nativeMacOS

            await store.resetViewedDayToToday()
            await store.refresh()
            // Skip live Jira — seed fake sprint below.

            guard let button = statusItem.button else {
                Prefs.jiraEnabled = savedJiraEnabled
                Prefs.jiraAccountEmail = savedJiraEmail
                Prefs.jiraSiteURL = savedJiraSite
                print("docs-capture: no status item")
                NSApp.terminate(nil)
                return
            }

            popover.behavior = .applicationDefined
            popover.animates = false
            if !popover.isShown {
                popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            }
            hardenPopoverBackground()
            // Seed after show; stores lock so refresh / reset cannot wipe samples.
            store.replaceViewedMeetingsForDocs(docsAgendaMeetings())
            jiraStore.replaceSprintForDocs(issues: docsSprintIssues(), sprintName: "Demo Sprint 12")
            // Let SwiftUI settle on content size / Jira list.
            try? await Task.sleep(nanoseconds: 900_000_000)

            let popoverWindow = popover.contentViewController?.view.window
            _ = DocsCapture.saveWindow(popoverWindow, name: "popover")

            // Meeting tooltip — pick the Zoom sample row.
            if let popoverWindow {
                jiraTooltip.hide()
                let meeting = store.viewedMeetings.first(where: { $0.joinURL != nil })
                    ?? store.viewedMeetings.first
                    ?? docsSampleMeeting()
                // Aim at the second agenda row (below day strip / header).
                let row = docsFakeRowRect(in: popoverWindow, fromTop: 150, height: 40)
                meetingHoverBridge.setMeeting(meeting, rowScreenRect: row)
                try? await Task.sleep(nanoseconds: 350_000_000)
                meetingTooltip.expandSectionsForDocs(["location", "notes"])
                try? await Task.sleep(nanoseconds: 450_000_000)
                _ = DocsCapture.saveWindow(meetingTooltip.panelWindow, name: "meeting-tooltip")
            }

            // Jira tooltip from the seeded DEMO ticket (not live data).
            if let issue = jiraStore.issues.first(where: { !$0.descriptionText.isEmpty })
                ?? jiraStore.issues.first,
               let popoverWindow {
                meetingTooltip.hide()
                let row = docsFakeRowRect(in: popoverWindow, fromTop: popoverWindow.frame.height - 100, height: 40)
                jiraHoverBridge.setIssue(issue, rowScreenRect: row)
                try? await Task.sleep(nanoseconds: 500_000_000)
                // Keep disclosures collapsed — full expanded descriptions are README-tall.
                _ = DocsCapture.saveWindow(jiraTooltip.panelWindow, name: "jira-tooltip")
            }

            meetingTooltip.hide()
            jiraTooltip.hide()
            popover.performClose(nil)

            preferences.show(store: store, jiraStore: jiraStore)
            try? await Task.sleep(nanoseconds: 500_000_000)
            if let prefs = NSApp.windows.first(where: { $0.title == "DayCue Preferences" }) {
                prefs.setContentSize(NSSize(width: 520, height: 780))
                prefs.center()
                try? await Task.sleep(nanoseconds: 300_000_000)
                _ = DocsCapture.saveWindow(prefs, name: "preferences")
                // Scroll to the Jira prefs block for a second shot (placeholder account only).
                docsScrollPreferencesToBottom(prefs)
                try? await Task.sleep(nanoseconds: 350_000_000)
                _ = DocsCapture.saveWindow(prefs, name: "preferences-jira")
            }

            Prefs.jiraEnabled = savedJiraEnabled
            Prefs.jiraAccountEmail = savedJiraEmail
            Prefs.jiraSiteURL = savedJiraSite

            print("docs-capture: done → \(DocsCapture.outputDirectory.path)")
            NSApp.terminate(nil)
        }
    }

    private func docsSampleMeeting() -> Meeting {
        docsAgendaMeetings().first(where: { $0.joinURL != nil }) ?? docsAgendaMeetings()[0]
    }

    /// Multi-tint sample agenda for README screenshots (blue + green calendars).
    private func docsAgendaMeetings() -> [Meeting] {
        let cal = Calendar.current
        let day = Date()
        let work = CalendarTint(red: 0.25, green: 0.55, blue: 0.95)
        let personal = CalendarTint(red: 0.20, green: 0.75, blue: 0.45)
        func make(
            id: String,
            hour: Int,
            minute: Int,
            duration: TimeInterval,
            title: String,
            tint: CalendarTint,
            calendarID: String,
            calendarName: String,
            join: String? = nil,
            location: String? = nil,
            notes: String? = nil
        ) -> Meeting {
            let start = cal.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
            return Meeting(
                id: id,
                title: title,
                start: start,
                end: start.addingTimeInterval(duration),
                calendarID: calendarID,
                calendarName: calendarName,
                calendarTint: tint,
                joinURL: join.flatMap(URL.init(string:)),
                isAllDay: false,
                location: location,
                notes: notes
            )
        }
        return [
            make(id: "docs-focus", hour: 9, minute: 0, duration: 1800, title: "Focus block",
                 tint: work, calendarID: "docs-work", calendarName: "Work"),
            make(id: "docs-standup", hour: 9, minute: 30, duration: 1800, title: "Team standup",
                 tint: work, calendarID: "docs-work", calendarName: "Work",
                 join: "https://zoom.us/j/5551234567",
                 location: "Zoom",
                 notes: "Quick sync\n• Wins\n• Blockers\n• Plan for today"),
            make(id: "docs-design", hour: 11, minute: 0, duration: 3600, title: "Design review",
                 tint: work, calendarID: "docs-work", calendarName: "Work",
                 location: "Conference Room B",
                 notes: "Walk through the new menu layout"),
            make(id: "docs-lunch", hour: 12, minute: 30, duration: 2700, title: "Lunch",
                 tint: personal, calendarID: "docs-personal", calendarName: "Personal"),
            make(id: "docs-errand", hour: 15, minute: 0, duration: 2700, title: "Errands",
                 tint: personal, calendarID: "docs-personal", calendarName: "Personal",
                 location: "Downtown",
                 notes: "Pick up package"),
        ]
    }

    /// Placeholder sprint tickets for README screenshots — never live Jira data.
    private func docsSprintIssues() -> [JiraIssue] {
        let site = URL(string: "https://your-site.atlassian.net")!
        let now = Date()
        func issue(
            key: String,
            summary: String,
            status: String,
            category: String,
            type: String = "Task",
            points: Double? = nil,
            due: String? = nil,
            activity: String = "",
            description: String = "",
            comments: [JiraCommentPreview] = [],
            updatedDaysAgo: Int = 1
        ) -> JiraIssue {
            let updated = Calendar.current.date(byAdding: .day, value: -updatedDaysAgo, to: now) ?? now
            return JiraIssue(
                key: key,
                summary: summary,
                status: status,
                statusCategory: category,
                issueType: type,
                updated: updated,
                activityLine: activity,
                recentComments: comments,
                descriptionText: description,
                storyPoints: points,
                dueDate: due,
                parentKey: nil,
                browseURL: site.appendingPathComponent("browse/\(key)")
            )
        }
        let stamp: (Int) -> String = { daysAgo in
            let d = Calendar.current.date(byAdding: .day, value: -daysAgo, to: now) ?? now
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "M/d/yy"
            return f.string(from: d)
        }
        return [
            issue(
                key: "DEMO-101",
                summary: "Ship the daily agenda spine with calendar-colored bubbles",
                status: "In Progress",
                category: "indeterminate",
                points: 5,
                due: "2026-12-15",
                activity: "\(stamp(0)) · 1 new comment",
                description: "Replace the plain meeting list with a vertical time spine. Each row should tint from the Calendar color and keep Zoom affordances.",
                comments: [
                    JiraCommentPreview(
                        id: "c1",
                        author: "Alex",
                        body: "Looks good in the mock — ship it.",
                        created: now.addingTimeInterval(-3600)
                    )
                ],
                updatedDaysAgo: 0
            ),
            issue(
                key: "DEMO-102",
                summary: "Add selectable popover appearance themes",
                status: "In Progress",
                category: "indeterminate",
                points: 3,
                due: "2026-12-12",
                activity: stamp(1),
                description: "Eight themes including Native macOS default. Apply to menu, floating strip, and hover cards."
            ),
            issue(
                key: "DEMO-103",
                summary: "Sortable Key / Status / Summary headers on the sprint list",
                status: "Backlog",
                category: "new",
                points: 2,
                activity: stamp(2),
                description: "Click a column header to sort ascending; click again to flip."
            ),
            issue(
                key: "DEMO-104",
                summary: "Expand location and notes in the meeting hover card",
                status: "Backlog",
                category: "new",
                points: 1,
                activity: stamp(3)
            ),
            issue(
                key: "DEMO-105",
                summary: "Docs capture should seed fake meetings and tickets",
                status: "Done",
                category: "done",
                type: "Story",
                points: 2,
                activity: stamp(4),
                updatedDaysAgo: 4
            ),
        ]
    }

    /// Screen rect for a synthetic row so the speech-bubble caret has something to aim at.
    private func docsFakeRowRect(in popoverWindow: NSWindow, fromTop: CGFloat, height: CGFloat) -> NSRect {
        let frame = popoverWindow.frame
        let y = frame.maxY - fromTop - height
        return NSRect(x: frame.minX + 8, y: y, width: max(40, frame.width - 16), height: height)
    }

    private func docsScrollPreferencesToBottom(_ window: NSWindow) {
        var stack: [NSView] = [window.contentView].compactMap { $0 }
        while let view = stack.popLast() {
            if let scroll = view as? NSScrollView {
                let doc = scroll.documentView
                let maxY = max(0, (doc?.bounds.height ?? 0) - scroll.contentView.bounds.height)
                scroll.contentView.scroll(to: NSPoint(x: 0, y: maxY))
                scroll.reflectScrolledClipView(scroll.contentView)
                return
            }
            stack.append(contentsOf: view.subviews)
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
        meetingTooltip.hide()
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        if let localClickMonitor { NSEvent.removeMonitor(localClickMonitor) }
    }

    private func setupPopover() {
        popover.behavior = .transient
        popover.delegate = self
        popover.contentSize = NSSize(width: Theme.popoverWidth, height: 120)
        popover.animates = true

        let popoverContentScreenRect: () -> NSRect? = { [weak self] in
            guard let view = self?.popover.contentViewController?.view,
                  let window = view.window else { return nil }
            // Use content bounds, not the popover window frame (that includes empty chrome).
            let inWindow = view.convert(view.bounds, to: nil)
            return window.convertToScreen(inWindow)
        }
        let holdPopover: () -> Void = { [weak self] in
            self?.popover.behavior = .applicationDefined
        }
        let releasePopover: () -> Void = { [weak self] in
            self?.popover.behavior = .transient
        }

        jiraTooltip.attach(
            bridge: jiraHoverBridge,
            popoverContentScreenRect: popoverContentScreenRect,
            // Keep NSPopover from auto-closing while the external tooltip is in use.
            // Outside-click monitors still dismiss both (they ignore this flag).
            holdPopover: holdPopover,
            releasePopover: releasePopover
        )
        meetingTooltip.attach(
            bridge: meetingHoverBridge,
            popoverContentScreenRect: popoverContentScreenRect,
            holdPopover: holdPopover,
            releasePopover: releasePopover
        )

        let root = PopoverView(
            store: store,
            jiraStore: jiraStore,
            jiraHoverBridge: jiraHoverBridge,
            meetingHoverBridge: meetingHoverBridge,
            onHoldPopover: { [weak self] in
                self?.jiraTooltip.hide()
                self?.meetingTooltip.hide()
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
            let jiraVisible = self.jiraTooltip.panelWindow?.isVisible == true
            let meetingVisible = self.meetingTooltip.panelWindow?.isVisible == true
            guard self.popover.isShown || jiraVisible || meetingVisible else {
                return event
            }
            // Alerts (transition errors, etc.) — leave UI alone until dismissed.
            if NSApp.modalWindow != nil { return event }

            let popoverWindow = self.popover.contentViewController?.view.window
            let statusWindow = self.statusItem.button?.window
            let jiraWindow = self.jiraTooltip.panelWindow
            let meetingWindow = self.meetingTooltip.panelWindow
            if let clicked = event.window {
                if clicked === popoverWindow
                    || clicked === statusWindow
                    || clicked === jiraWindow
                    || clicked === meetingWindow {
                    return event
                }
                // Status / comment forms are floating panels — keep them usable.
                if clicked.level == .floating,
                   clicked.title.contains("→")
                    || clicked.title.localizedCaseInsensitiveContains("comment") {
                    return event
                }
            }
            self.closePopoverAndTooltip()
            return event
        }
    }

    /// Close the menu + hover cards. Safe to call when none are shown.
    private func closePopoverAndTooltip() {
        let tooltipVisible = jiraTooltip.panelWindow?.isVisible == true
            || meetingTooltip.panelWindow?.isVisible == true
        guard popover.isShown || tooltipVisible else { return }
        jiraTooltip.hide()
        meetingTooltip.hide()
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
        // Docs capture seeds viewedMeetings after show — don't wipe them.
        guard !DocsCapture.isEnabled else { return }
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
        meetingTooltip.hide()
        Task { await store.resetViewedDayToToday() }
    }
}
