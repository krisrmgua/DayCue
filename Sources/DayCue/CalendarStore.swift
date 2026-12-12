import AppKit
import Foundation
import EventKit
import Combine

final class CalendarStore: ObservableObject {
    /// Always today’s meetings — used by the floating cue, alerts, and status tooltip.
    @Published private(set) var meetings: [Meeting] = []
    /// Popover day browser; independent of `meetings` so navigating days never breaks the cue.
    @Published private(set) var viewedDay: Date = Calendar.current.startOfDay(for: Date())
    @Published private(set) var viewedMeetings: [Meeting] = []
    @Published private(set) var calendars: [DayCueCalendar] = []
    @Published private(set) var authStatus: EKAuthorizationStatus = EKEventStore.authorizationStatus(for: .event)
    @Published private(set) var authError: String?
    @Published private(set) var lastRefresh: Date?

    /// Poll interval for new / moved meetings (Google sync often skips live EventKit pings).
    static let refreshInterval: TimeInterval = 60

    private let store = EKEventStore()
    private var refreshTimer: Timer?
    private var changeObserver: NSObjectProtocol?
    private var prefsObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?
    private var changeRefreshWorkItem: DispatchWorkItem?
    /// When set, refresh / day navigation must not overwrite `viewedMeetings` (README capture).
    private var docsCaptureMeetingsLocked = false

    var isViewingToday: Bool {
        Calendar.current.isDateInToday(viewedDay)
    }

    func start() {
        Task { await bootstrapAccess() }

        // `.common` so the timer still fires while menus / tracking run loops are active.
        let timer = Timer(timeInterval: Self.refreshInterval, repeats: true) { [weak self] _ in
            Task { await self?.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer

        changeObserver = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: store,
            queue: .main
        ) { [weak self] _ in
            self?.scheduleDebouncedRefresh()
        }
        prefsObserver = NotificationCenter.default.addObserver(
            forName: .dayCueCalendarsChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { await self?.refresh() }
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { await self?.refresh() }
        }
    }

    func stop() {
        refreshTimer?.invalidate()
        refreshTimer = nil
        changeRefreshWorkItem?.cancel()
        changeRefreshWorkItem = nil
        if let changeObserver {
            NotificationCenter.default.removeObserver(changeObserver)
            self.changeObserver = nil
        }
        if let prefsObserver {
            NotificationCenter.default.removeObserver(prefsObserver)
            self.prefsObserver = nil
        }
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
    }

    /// EventKit change storms (Google sync) → one refresh shortly after the burst.
    private func scheduleDebouncedRefresh() {
        changeRefreshWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { await self?.refresh() }
        }
        changeRefreshWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    /// Launch path: never re-prompt if the user already decided.
    /// Only calls the system dialog when status is still `.notDetermined`.
    func bootstrapAccess() async {
        let status = EKEventStore.authorizationStatus(for: .event)
        await MainActor.run { self.authStatus = status }

        if Self.isAuthorized(status) {
            await refresh()
            return
        }

        if status == .notDetermined {
            await requestAccessAndRefresh()
            return
        }

        // denied / restricted / writeOnly — explain, do not auto-prompt again
        await MainActor.run {
            self.authError = Self.message(for: status)
            self.meetings = []
        }
    }

    /// Explicit user action (Grant button). Safe to show the system dialog.
    func requestAccessAndRefresh() async {
        let before = EKEventStore.authorizationStatus(for: .event)
        await MainActor.run { self.authStatus = before }

        if Self.isAuthorized(before) {
            await refresh()
            return
        }

        do {
            let granted: Bool
            if #available(macOS 14.0, *) {
                granted = try await store.requestFullAccessToEvents()
            } else {
                granted = try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Bool, Error>) in
                    store.requestAccess(to: .event) { ok, error in
                        if let error {
                            cont.resume(throwing: error)
                        } else {
                            cont.resume(returning: ok)
                        }
                    }
                }
            }
            let after = EKEventStore.authorizationStatus(for: .event)
            await MainActor.run {
                self.authStatus = after
                if Self.isAuthorized(after) || granted {
                    self.authError = nil
                } else {
                    self.authError = Self.message(for: after)
                    self.meetings = []
                }
            }
            if Self.isAuthorized(after) || granted {
                await refresh()
            }
        } catch {
            await MainActor.run {
                self.authError = error.localizedDescription
                self.authStatus = EKEventStore.authorizationStatus(for: .event)
            }
        }
    }

    func refresh() async {
        let status = EKEventStore.authorizationStatus(for: .event)
        guard Self.isAuthorized(status) else {
            await MainActor.run {
                self.authStatus = status
                if status != .notDetermined {
                    self.authError = Self.message(for: status)
                }
            }
            return
        }

        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let day = await MainActor.run { self.viewedDay }

        let ekCalendars = store.calendars(for: .event)
        let available = ekCalendars
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
            .map { ekCal in
                let system = CalendarTint.from(cgColor: ekCal.cgColor, calendarID: ekCal.calendarIdentifier)
                return DayCueCalendar(
                    id: ekCal.calendarIdentifier,
                    name: ekCal.title,
                    systemTint: system,
                    tint: Prefs.resolvedCalendarTint(id: ekCal.calendarIdentifier, system: system)
                )
            }

        let ekEnabled = ekCalendars.filter { Prefs.isCalendarEnabled($0.calendarIdentifier) }
        let todayMeetings = Self.fetchMeetings(store: store, day: today, calendars: ekEnabled, allEmpty: ekCalendars.isEmpty)
        let dayMeetings: [Meeting]
        if cal.isDate(day, inSameDayAs: today) {
            dayMeetings = todayMeetings
        } else {
            dayMeetings = Self.fetchMeetings(store: store, day: day, calendars: ekEnabled, allEmpty: ekCalendars.isEmpty)
        }

        await MainActor.run {
            self.calendars = available
            self.meetings = todayMeetings
            if !self.docsCaptureMeetingsLocked {
                self.viewedMeetings = dayMeetings
            }
            self.lastRefresh = Date()
            self.authStatus = EKEventStore.authorizationStatus(for: .event)
            self.authError = nil
        }
    }

    /// Popover day browser — does not touch today’s cue/`meetings` list.
    func setViewedDay(_ date: Date) async {
        let cal = Calendar.current
        let start = cal.startOfDay(for: date)
        await MainActor.run { self.viewedDay = start }

        if await MainActor.run(body: { self.docsCaptureMeetingsLocked }) {
            return
        }

        let status = EKEventStore.authorizationStatus(for: .event)
        guard Self.isAuthorized(status) else {
            await MainActor.run { self.viewedMeetings = [] }
            return
        }

        let ekCalendars = store.calendars(for: .event)
        let ekEnabled = ekCalendars.filter { Prefs.isCalendarEnabled($0.calendarIdentifier) }
        let mapped = Self.fetchMeetings(store: store, day: start, calendars: ekEnabled, allEmpty: ekCalendars.isEmpty)
        await MainActor.run { self.viewedMeetings = mapped }
    }

    func resetViewedDayToToday() async {
        await setViewedDay(Date())
    }

    func shiftViewedDay(by days: Int) async {
        let current = await MainActor.run { self.viewedDay }
        guard let next = Calendar.current.date(byAdding: .day, value: days, to: current) else { return }
        await setViewedDay(next)
    }

    /// Docs capture only — replace the viewed-day list so README shots show the agenda spine.
    @MainActor
    func replaceViewedMeetingsForDocs(_ meetings: [Meeting]) {
        docsCaptureMeetingsLocked = true
        viewedMeetings = meetings
        objectWillChange.send()
    }

    private static func fetchMeetings(
        store: EKEventStore,
        day: Date,
        calendars: [EKCalendar],
        allEmpty: Bool
    ) -> [Meeting] {
        if allEmpty || calendars.isEmpty {
            return []
        }
        let cal = Calendar.current
        let start = cal.startOfDay(for: day)
        guard let end = cal.date(byAdding: .day, value: 1, to: start) else { return [] }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: calendars)
        // EventKit’s predicate can include recurring instances outside the range —
        // keep only events that actually overlap this local calendar day.
        return store.events(matching: predicate)
            .filter { !$0.isAllDay }
            .filter { $0.startDate < end && $0.endDate > start }
            .sorted { $0.startDate < $1.startDate }
            .map(Meeting.from)
    }

    var nextCueMeeting: Meeting? {
        let now = Date()
        return meetings.first {
            $0.end > now && Prefs.isCalendarAlertEnabled($0.calendarID)
        }
    }

    static func isAuthorized(_ status: EKAuthorizationStatus) -> Bool {
        if #available(macOS 14.0, *) {
            return status == .fullAccess || status == .authorized
        }
        return status == .authorized
    }

    static func message(for status: EKAuthorizationStatus) -> String {
        if #available(macOS 14.0, *) {
            switch status {
            case .fullAccess, .authorized:
                return ""
            case .writeOnly:
                return "DayCue needs Full Access (not Add Events Only) to list meetings. Use Grant Full Access or System Settings → Privacy & Security → Calendars."
            case .denied, .restricted:
                return "Calendar access is off. Enable DayCue under System Settings → Privacy & Security → Calendars."
            case .notDetermined:
                return "Calendar access needed."
            @unknown default:
                return "Calendar access needed."
            }
        }
        switch status {
        case .authorized:
            return ""
        case .denied, .restricted:
            return "Calendar access is off. Enable DayCue under System Settings → Privacy & Security → Calendars."
        default:
            return "Calendar access needed."
        }
    }
}
