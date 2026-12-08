import Foundation
import EventKit
import Combine

final class CalendarStore: ObservableObject {
    @Published private(set) var meetings: [Meeting] = []
    @Published private(set) var authStatus: EKAuthorizationStatus = EKEventStore.authorizationStatus(for: .event)
    @Published private(set) var authError: String?
    @Published private(set) var lastRefresh: Date?

    private let store = EKEventStore()
    private var refreshTimer: Timer?
    private var changeObserver: NSObjectProtocol?

    func start() {
        Task { await requestAccessAndRefresh() }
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
    }

    func stop() {
        refreshTimer?.invalidate()
        refreshTimer = nil
        if let changeObserver {
            NotificationCenter.default.removeObserver(changeObserver)
            self.changeObserver = nil
        }
    }

    func requestAccessAndRefresh() async {
        await MainActor.run {
            self.authStatus = EKEventStore.authorizationStatus(for: .event)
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
            await MainActor.run {
                self.authStatus = EKEventStore.authorizationStatus(for: .event)
                if granted {
                    self.authError = nil
                } else {
                    self.authError = "Calendar access denied. Enable it in System Settings → Privacy & Security → Calendars."
                    self.meetings = []
                }
            }
            if granted {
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
            }
            return
        }

        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        guard let end = cal.date(byAdding: .day, value: 1, to: start) else { return }

        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        let events = store.events(matching: predicate)
            .filter { !$0.isAllDay }
            .sorted { $0.startDate < $1.startDate }

        let mapped = events.map(Meeting.from)
        await MainActor.run {
            self.meetings = mapped
            self.lastRefresh = Date()
            self.authStatus = EKEventStore.authorizationStatus(for: .event)
            self.authError = nil
        }
    }

    /// Next timed meeting that hasn't ended yet (in progress or upcoming).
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
}
