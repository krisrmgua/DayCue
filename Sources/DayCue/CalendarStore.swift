import Foundation
import EventKit
import Combine

final class CalendarStore: ObservableObject {
    @Published private(set) var meetings: [Meeting] = []
    @Published private(set) var calendars: [DayCueCalendar] = []
    @Published private(set) var authStatus: EKAuthorizationStatus = EKEventStore.authorizationStatus(for: .event)
    @Published private(set) var authError: String?
    @Published private(set) var lastRefresh: Date?

    private let store = EKEventStore()
    private var refreshTimer: Timer?
    private var changeObserver: NSObjectProtocol?
    private var prefsObserver: NSObjectProtocol?

    func start() {
        Task { await bootstrapAccess() }
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { await self?.refresh() }
        }
        changeObserver = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: store,
            queue: .main
        ) { [weak self] _ in
            Task { await self?.refresh() }
        }
        prefsObserver = NotificationCenter.default.addObserver(
            forName: .dayCueCalendarsChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { await self?.refresh() }
        }
    }

    func stop() {
        refreshTimer?.invalidate()
        refreshTimer = nil
        if let changeObserver {
            NotificationCenter.default.removeObserver(changeObserver)
            self.changeObserver = nil
        }
        if let prefsObserver {
            NotificationCenter.default.removeObserver(prefsObserver)
            self.prefsObserver = nil
        }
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
        let start = cal.startOfDay(for: Date())
        guard let end = cal.date(byAdding: .day, value: 1, to: start) else { return }

        let ekCalendars = store.calendars(for: .event)
        let available = ekCalendars
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
            .map { cal in
                let system = CalendarTint.from(cgColor: cal.cgColor, calendarID: cal.calendarIdentifier)
                return DayCueCalendar(
                    id: cal.calendarIdentifier,
                    name: cal.title,
                    systemTint: system,
                    tint: Prefs.resolvedCalendarTint(id: cal.calendarIdentifier, system: system)
                )
            }

        let ekEnabled = ekCalendars.filter { Prefs.isCalendarEnabled($0.calendarIdentifier) }
        let mapped: [Meeting]
        if ekCalendars.isEmpty {
            mapped = []
        } else if ekEnabled.isEmpty {
            // User turned every calendar off.
            mapped = []
        } else {
            let predicate = store.predicateForEvents(withStart: start, end: end, calendars: ekEnabled)
            mapped = store.events(matching: predicate)
                .filter { !$0.isAllDay }
                .sorted { $0.startDate < $1.startDate }
                .map(Meeting.from)
        }

        await MainActor.run {
            self.calendars = available
            self.meetings = mapped
            self.lastRefresh = Date()
            self.authStatus = EKEventStore.authorizationStatus(for: .event)
            self.authError = nil
        }
    }

    var nextCueMeeting: Meeting? {
        let now = Date()
        return meetings.first { $0.end > now }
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
