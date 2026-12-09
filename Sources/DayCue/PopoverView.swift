import SwiftUI
import EventKit

struct PopoverView: View {
    @ObservedObject var store: CalendarStore
    var onPreferences: () -> Void
    var onQuit: () -> Void
    var onResize: (NSSize) -> Void

    @State private var menuBarIcon: MenuBarIconChoice = Prefs.menuBarIcon
    @State private var menuBarIconWhite: Bool = Prefs.menuBarIconWhite
    @State private var hoveredMeetingID: String?
    @State private var appearanceEpoch = 0

    @AppStorage(Prefs.Key.showTimeline) private var showTimeline = true
    @AppStorage(Prefs.Key.workdayStart) private var workdayStartHour = 9
    @AppStorage(Prefs.Key.workdayEnd) private var workdayEndHour = 17

    private let maxListHeight: CGFloat = 420

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if CalendarStore.isAuthorized(store.authStatus),
               showTimeline,
               !store.viewedMeetings.isEmpty {
                DayTimeline(
                    meetings: store.viewedMeetings,
                    day: store.viewedDay,
                    hoveredMeetingID: $hoveredMeetingID,
                    startHour: workdayStartHour,
                    endHour: workdayEndHour
                )
                .id("\(appearanceEpoch)-\(store.viewedDay.timeIntervalSince1970)")
            }
            content
            Divider()
            footer
        }
        .frame(width: Theme.popoverWidth)
        .fixedSize(horizontal: true, vertical: true)
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: PopoverSizeKey.self, value: geo.size)
            }
        )
        .onPreferenceChange(PopoverSizeKey.self) { size in
            guard size.width > 0, size.height > 0 else { return }
            onResize(NSSize(width: Theme.popoverWidth, height: ceil(size.height)))
        }
        .onAppear {
            menuBarIcon = Prefs.menuBarIcon
            menuBarIconWhite = Prefs.menuBarIconWhite
        }
        .onReceive(NotificationCenter.default.publisher(for: .dayCueMenuBarIconChanged)) { _ in
            menuBarIcon = Prefs.menuBarIcon
            menuBarIconWhite = Prefs.menuBarIconWhite
        }
        .onReceive(NotificationCenter.default.publisher(for: .dayCueCalendarsChanged)) { _ in
            appearanceEpoch &+= 1
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(nsImage: MenuBarIcon.previewImage(choice: menuBarIcon, white: menuBarIconWhite)
                  ?? MenuBarIcon.image(choice: menuBarIcon, white: menuBarIconWhite))
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: 18, height: 18)

            Text("DayCue")
                .font(.system(size: 13, weight: .semibold))

            Text("·")
                .foregroundStyle(Theme.muted)

            dayTitleLabel
                .lineLimit(1)

            Spacer(minLength: 8)

            dayNavigator
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 4)
    }

    private var dayNavigator: some View {
        HStack(spacing: 4) {
            Button {
                Task { await store.shiftViewedDay(by: -1) }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .help("Previous day")

            Button(store.isViewingToday ? "Today" : "Go2 Today") {
                guard !store.isViewingToday else { return }
                Task { await store.resetViewedDayToToday() }
            }
            .buttonStyle(.borderless)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(store.isViewingToday ? Theme.todayGreen : Theme.neonYellow)
            .help(store.isViewingToday ? "Viewing today" : "Go to today")

            Button {
                Task { await store.shiftViewedDay(by: 1) }
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .help("Next day")
        }
    }

    private var dayTitleLabel: some View {
        let f = DateFormatter()
        f.dateFormat = "EEE, d MMM"
        return Text(f.string(from: store.viewedDay))
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(store.isViewingToday ? Theme.todayGreen : Theme.neonYellow)
    }

    @ViewBuilder
    private var content: some View {
        if !CalendarStore.isAuthorized(store.authStatus) {
            VStack(alignment: .leading, spacing: 10) {
                Text(store.authError ?? "Calendar access needed.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Grant Full Access") {
                    Task { await store.requestAccessAndRefresh() }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                Button("Open System Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(.link)
                .font(.system(size: 11))
                Text("Choose Full Access when macOS asks. Reinstalls of an unsigned build can clear this once.")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.muted.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
        } else if store.viewedMeetings.isEmpty {
            Text(store.isViewingToday ? "No meetings today." : "No meetings this day.")
                .font(.system(size: 12))
                .foregroundStyle(Theme.muted)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            let list = VStack(alignment: .leading, spacing: 0) {
                ForEach(store.viewedMeetings) { meeting in
                    MeetingRow(
                        meeting: meeting,
                        isHighlighted: hoveredMeetingID == meeting.id
                    ) {
                        openMeeting(meeting)
                    }
                    .onHover { hovering in
                        if hovering {
                            hoveredMeetingID = meeting.id
                        } else if hoveredMeetingID == meeting.id {
                            hoveredMeetingID = nil
                        }
                    }
                }
            }
            .padding(.vertical, 4)

            // Only scroll when the day is long; otherwise hug content.
            if estimatedListHeight > maxListHeight {
                ScrollView {
                    list
                }
                .frame(height: maxListHeight)
            } else {
                list
            }
        }
    }

    /// Compact row ~22pt + padding.
    private var estimatedListHeight: CGFloat {
        CGFloat(store.viewedMeetings.count) * 22 + 8
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Button {
                onPreferences()
            } label: {
                Label("Preferences", systemImage: "gearshape")
            }
            .buttonStyle(.borderless)
            .font(.system(size: 11))

            Button("Refresh") {
                Task { await store.refresh() }
            }
            .buttonStyle(.borderless)
            .font(.system(size: 11))

            Spacer()

            Text(appVersionLabel)
                .font(.system(size: 10).monospacedDigit())
                .foregroundStyle(Theme.muted)
                .help("DayCue version")

            Button("Quit") {
                onQuit()
            }
            .buttonStyle(.borderless)
            .font(.system(size: 11))
            .foregroundStyle(.red.opacity(0.85))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var appVersionLabel: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "0.0.0"
        return "v\(version)"
    }

    private func openMeeting(_ meeting: Meeting) {
        guard let url = meeting.openURL else { return }
        let https: URL? = {
            guard let join = meeting.joinURL else { return nil }
            return JoinLinkFinder.httpsFallback(from: join)
                ?? ((join.scheme?.lowercased() == "https" || join.scheme?.lowercased() == "http") ? join : nil)
        }()
        MeetingOpener.open(url, httpsFallback: https)
    }
}

private struct PopoverSizeKey: PreferenceKey {
    static var defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        value = nextValue()
    }
}

private struct MeetingRow: View {
    let meeting: Meeting
    var isHighlighted: Bool = false
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 8) {
                statusIcon
                    .frame(width: 16, height: 16)

                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(meeting.calendarTint.color)
                    .frame(width: 2.5, height: 14)
                    .accessibilityHidden(true)

                Text(meeting.startTimeLabel)
                    .font(.system(size: 12))
                    .foregroundStyle(foreground)
                    .monospacedDigit()
                    .frame(width: 68, alignment: .leading)

                Text(meeting.title)
                    .font(.system(size: 12, weight: (meeting.isHappening || isHighlighted) ? .semibold : .regular))
                    .foregroundStyle(foreground)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 3)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isHighlighted ? meeting.calendarTint.color.opacity(0.42) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(isHighlighted ? meeting.calendarTint.color.opacity(0.85) : Color.clear, lineWidth: 1)
            )
            .opacity(meeting.isPast && !isHighlighted ? 0.45 : 1)
            .animation(.easeOut(duration: 0.12), value: isHighlighted)
        }
        .buttonStyle(.plain)
        // Do not .disabled(no Zoom) — SwiftUI greys disabled rows and made upcoming
        // non-Zoom meetings look "past". Click is a no-op without a link.
        .help(meeting.joinURL == nil ? "\(meeting.timeRangeLabel) · no join link" : "Open meeting · \(meeting.timeRangeLabel)")
    }

    private var foreground: Color {
        if isHighlighted { return .primary }
        if meeting.isPast { return .secondary }
        return .primary
    }

    @ViewBuilder
    private var statusIcon: some View {
        if meeting.zoomURL != nil {
            ZoomGlyph()
        } else {
            Circle()
                .fill(Theme.timelineStroke)
                .frame(width: 8, height: 8)
        }
    }
}

private struct ZoomGlyph: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(Theme.zoomBlue)
            Image(systemName: "video.fill")
                .font(.system(size: 7, weight: .bold))
                .foregroundStyle(.white)
        }
        .frame(width: 14, height: 14)
    }
}
