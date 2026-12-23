import SwiftUI
import EventKit

struct PopoverView: View {
    @ObservedObject var store: CalendarStore
    @ObservedObject var jiraStore: JiraStore
    var jiraHoverBridge: JiraHoverBridge
    var meetingHoverBridge: MeetingHoverBridge
    var onHoldPopover: (() -> Void)? = nil
    var onReleasePopover: (() -> Void)? = nil
    var onPreferences: () -> Void
    var onQuit: () -> Void
    var onResize: (NSSize) -> Void

    @State private var menuBarIcon: MenuBarIconChoice = Prefs.menuBarIcon
    @State private var menuBarIconWhite: Bool = Prefs.menuBarIconWhite
    @State private var menuBarIconDarkBackground: Bool = Prefs.menuBarIconDarkBackground
    @State private var hoveredMeetingID: String?
    @State private var hoveredIssueKey: String?
    @State private var appearanceEpoch = 0
    @State private var jiraSortColumn: JiraSortColumn = .key
    @State private var jiraSortAscending = true

    @AppStorage(Prefs.Key.showTimeline) private var showTimeline = true
    @AppStorage(Prefs.Key.workdayStart) private var workdayStartHour = 9
    @AppStorage(Prefs.Key.workdayEnd) private var workdayEndHour = 17
    @AppStorage(Prefs.Key.jiraEnabled) private var jiraEnabled = false

    private let maxListHeight: CGFloat = 420
    private let maxJiraListHeight: CGFloat = 220

    private var sortedJiraIssues: [JiraIssue] {
        let ascending = jiraSortAscending
        return jiraStore.issues.sorted { a, b in
            let cmp: ComparisonResult
            switch jiraSortColumn {
            case .key:
                cmp = a.key.compare(b.key, options: [.numeric, .caseInsensitive])
            case .status:
                cmp = Self.statusSortKey(a).compare(Self.statusSortKey(b), options: .caseInsensitive)
            case .summary:
                cmp = a.summary.compare(b.summary, options: [.caseInsensitive, .diacriticInsensitive])
            }
            if cmp == .orderedSame {
                return a.key < b.key
            }
            return ascending ? cmp == .orderedAscending : cmp == .orderedDescending
        }
    }

    private static func statusSortKey(_ issue: JiraIssue) -> String {
        let cat: String
        switch issue.statusCategory {
        case "indeterminate": cat = "1"
        case "done": cat = "2"
        default: cat = "0"
        }
        return "\(cat)\t\(issue.status)"
    }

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
            if jiraEnabled {
                jiraSection
            }
            Divider()
            footer
        }
        .frame(width: Theme.popoverWidth)
        .fixedSize(horizontal: true, vertical: true)
        .background {
            Theme.chromeBackground()
        }
        .preferredColorScheme(Theme.prefersDark ? .dark : .light)
        .id("appearance-\(Prefs.appearance.rawValue)-\(appearanceEpoch)")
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
            menuBarIconDarkBackground = Prefs.menuBarIconDarkBackground
        }
        .onReceive(NotificationCenter.default.publisher(for: .dayCueMenuBarIconChanged)) { _ in
            menuBarIcon = Prefs.menuBarIcon
            menuBarIconWhite = Prefs.menuBarIconWhite
            menuBarIconDarkBackground = Prefs.menuBarIconDarkBackground
        }
        .onReceive(NotificationCenter.default.publisher(for: .dayCueCalendarsChanged)) { _ in
            appearanceEpoch &+= 1
        }
        .onReceive(NotificationCenter.default.publisher(for: .dayCueAppearanceChanged)) { _ in
            appearanceEpoch &+= 1
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(nsImage: headerMenuBarImage)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(
                    width: menuBarIconDarkBackground ? 26 : 18,
                    height: menuBarIconDarkBackground ? 22 : 18
                )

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

    private var headerMenuBarImage: NSImage {
        let useWhite = menuBarIconWhite || menuBarIconDarkBackground
        var image = MenuBarIcon.previewImage(choice: menuBarIcon, white: useWhite)
            ?? MenuBarIcon.image(choice: menuBarIcon, white: useWhite)
        if menuBarIconDarkBackground {
            image = MenuBarIcon.withDarkBarBackground(image)
        }
        return image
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
            // Layout 7 — Daily Agenda: vertical time spine + tinted meeting cards.
            let meetings = store.viewedMeetings
            let list = VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(meetings.enumerated()), id: \.element.id) { index, meeting in
                    AgendaMeetingRow(
                        meeting: meeting,
                        isFirst: index == 0,
                        isLast: index == meetings.count - 1,
                        isHighlighted: hoveredMeetingID == meeting.id
                    ) {
                        openMeeting(meeting)
                    }
                    .background(
                        ScreenFrameReader(enabled: hoveredMeetingID == meeting.id) { rect in
                            meetingHoverBridge.setRowFrame(rect)
                        }
                        .id("meeting-frame-\(meeting.id)")
                    )
                    .onHover { hovering in
                        if hovering {
                            hoveredMeetingID = meeting.id
                            hoveredIssueKey = nil
                            jiraHoverBridge.clear()
                            meetingHoverBridge.setMeeting(meeting)
                        } else if hoveredMeetingID == meeting.id {
                            hoveredMeetingID = nil
                            meetingHoverBridge.scheduleClear?(meeting.id)
                        }
                    }
                }
            }
            .padding(.vertical, 6)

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

    /// Agenda card row ~40pt + padding.
    private var estimatedListHeight: CGFloat {
        CGFloat(store.viewedMeetings.count) * 40 + 12
    }

    private var jiraSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Divider()
            HStack(spacing: 6) {
                Image(systemName: "ticket")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.muted)
                Group {
                    if let title = jiraStore.listTitle, !title.isEmpty {
                        Text(title)
                    } else {
                        Text(Prefs.jiraTicketSource.listTitle)
                    }
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.primaryText)
                .lineLimit(1)
                .truncationMode(.tail)
                Spacer(minLength: 4)
                if jiraStore.isLoading {
                    ProgressView()
                        .controlSize(.mini)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 4)

            if let err = jiraStore.lastError, jiraStore.issues.isEmpty {
                Text(err)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.brandCoral)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
                    .fixedSize(horizontal: false, vertical: true)
            } else if jiraStore.issues.isEmpty {
                Text(jiraStore.isLoading ? "Loading tickets…" : "No tickets.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.muted)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
            } else {
                jiraColumnHeaders
                    .padding(.horizontal, 12)
                    .padding(.bottom, 2)

                let list = VStack(alignment: .leading, spacing: 0) {
                    ForEach(sortedJiraIssues) { issue in
                        JiraIssueRow(
                            issue: issue,
                            isHighlighted: hoveredIssueKey == issue.key,
                            onOpen: {
                                NSWorkspace.shared.open(issue.browseURL)
                            },
                            onAddComment: {
                                jiraHoverBridge.clear()
                                meetingHoverBridge.clear()
                                onHoldPopover?()
                                JiraTransitionUI.presentCommentForm(
                                    for: issue,
                                    store: jiraStore,
                                    releasePopover: onReleasePopover
                                )
                            },
                            onChangeStatus: {
                                jiraHoverBridge.clear()
                                meetingHoverBridge.clear()
                                JiraTransitionUI.presentMenu(
                                    for: issue,
                                    store: jiraStore,
                                    holdPopover: onHoldPopover,
                                    releasePopover: onReleasePopover
                                )
                            }
                        )
                        .background(
                            ScreenFrameReader(enabled: hoveredIssueKey == issue.key) { rect in
                                jiraHoverBridge.setRowFrame(rect)
                            }
                            .id("jira-frame-\(issue.key)")
                        )
                        .onHover { hovering in
                            if hovering {
                                hoveredIssueKey = issue.key
                                hoveredMeetingID = nil
                                meetingHoverBridge.clear()
                                jiraHoverBridge.setIssue(issue)
                                if issue.activityLine.contains("comment") {
                                    Task {
                                        await jiraStore.refreshComments(for: issue.key)
                                        if let updated = jiraStore.issues.first(where: { $0.key == issue.key }),
                                           hoveredIssueKey == issue.key
                                            || jiraHoverBridge.issue?.key == issue.key {
                                            jiraHoverBridge.setIssue(updated)
                                        }
                                    }
                                }
                            } else if hoveredIssueKey == issue.key {
                                hoveredIssueKey = nil
                                // Delay clear so the cursor can reach the tooltip to expand fields.
                                jiraHoverBridge.scheduleClear?(issue.key)
                            }
                        }
                    }
                }
                .padding(.bottom, 4)

                let estimated = CGFloat(sortedJiraIssues.count) * 36 + 4
                if estimated > maxJiraListHeight {
                    ScrollView {
                        list
                    }
                    .frame(height: maxJiraListHeight)
                } else {
                    list
                }
            }
        }
    }

    private var jiraColumnHeaders: some View {
        HStack(alignment: .center, spacing: JiraSprintColumns.spacing) {
            HStack(spacing: JiraSprintColumns.spacing) {
                jiraSortHeader("Key", column: .key)
                    .frame(width: JiraSprintColumns.keyWidth, alignment: .leading)
                jiraSortHeader("Status", column: .status)
                    .frame(width: JiraSprintColumns.statusWidth, alignment: .leading)
            }
            .frame(width: JiraSprintColumns.metaWidth, alignment: .leading)

            jiraSortHeader("Summary", column: .summary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func jiraSortHeader(_ title: String, column: JiraSortColumn) -> some View {
        Button {
            if jiraSortColumn == column {
                jiraSortAscending.toggle()
            } else {
                jiraSortColumn = column
                jiraSortAscending = true
            }
        } label: {
            HStack(spacing: 2) {
                Text(title)
                    .font(.system(size: 10, weight: .semibold))
                if jiraSortColumn == column {
                    Image(systemName: jiraSortAscending ? "chevron.up" : "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                }
            }
            .foregroundStyle(Theme.muted)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(jiraSortColumn == column
              ? (jiraSortAscending ? "Sorted ascending — click to reverse" : "Sorted descending — click to reverse")
              : "Sort by \(title)")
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
                Task {
                    await store.refresh()
                    await jiraStore.refresh()
                }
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

private enum JiraSortColumn {
    case key, status, summary
}

private enum JiraSprintColumns {
    static let keyWidth: CGFloat = 92
    static let statusWidth: CGFloat = 78
    static let spacing: CGFloat = 6
    static var metaWidth: CGFloat { keyWidth + spacing + statusWidth }
}

private struct PopoverSizeKey: PreferenceKey {
    static var defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        value = nextValue()
    }
}

/// Layout 7 Daily Agenda row: calendar-color rail + bubble spine + title card.
private struct AgendaMeetingRow: View {
    let meeting: Meeting
    var isFirst: Bool = false
    var isLast: Bool = false
    var isHighlighted: Bool = false
    let onOpen: () -> Void

    private var tint: Color { meeting.calendarTint.color }
    private let rowHeight: CGFloat = 40

    var body: some View {
        Button(action: onOpen) {
            HStack(alignment: .center, spacing: 8) {
                // Far-left calendar color bar (matches meeting tint).
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(tint)
                    .frame(width: 4, height: rowHeight - 4)
                    .shadow(color: tint.opacity(0.55), radius: 3, y: 0)
                    .opacity(meeting.isPast && !isHighlighted ? 0.45 : 1)

                Text(meeting.startTimeLabel)
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(timeForeground)
                    .frame(width: 58, alignment: .trailing)

                spineColumn
                    .frame(width: 14, height: rowHeight)

                HStack(spacing: 8) {
                    Text(meeting.title)
                        .font(.system(size: 12, weight: (meeting.isHappening || isHighlighted) ? .semibold : .medium))
                        .foregroundStyle(titleForeground)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: 0)

                    if meeting.zoomURL != nil {
                        ZoomGlyph()
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: rowHeight - 4)
                .background(
                    RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                        .fill(cardFill)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                        .strokeBorder(cardStroke, lineWidth: isHighlighted ? 1.25 : 0.75)
                )
            }
            .padding(.leading, 10)
            .padding(.trailing, 12)
            .padding(.vertical, 2)
            .contentShape(Rectangle())
            .opacity(meeting.isPast && !isHighlighted ? 0.55 : 1)
            .animation(.easeOut(duration: 0.12), value: isHighlighted)
        }
        .buttonStyle(.plain)
        .help(meeting.joinURL == nil ? "\(meeting.timeRangeLabel) · no join link" : "Open meeting · \(meeting.timeRangeLabel)")
    }

    private var spineColumn: some View {
        GeometryReader { geo in
            let midY = geo.size.height * 0.5
            let rail = Color.primary.opacity(Theme.prefersDark ? 0.28 : 0.18)
            ZStack {
                // Neutral continuous rail; bubbles carry the meeting color.
                if !isFirst {
                    Rectangle()
                        .fill(rail)
                        .frame(width: 1.5, height: midY)
                        .position(x: geo.size.width * 0.5, y: midY * 0.5)
                }
                if !isLast {
                    Rectangle()
                        .fill(rail)
                        .frame(width: 1.5, height: geo.size.height - midY)
                        .position(x: geo.size.width * 0.5, y: midY + (geo.size.height - midY) * 0.5)
                }

                Circle()
                    .fill(Theme.palette.surface.opacity(0.95))
                    .overlay(
                        Circle()
                            .strokeBorder(tint, lineWidth: 2)
                    )
                    .overlay(
                        Circle()
                            .fill(tint)
                            .frame(width: 5, height: 5)
                    )
                    .frame(width: 11, height: 11)
                    .shadow(color: tint.opacity(isHighlighted || meeting.isHappening ? 0.65 : 0.35), radius: 3)
                    .position(x: geo.size.width * 0.5, y: midY)
            }
        }
    }

    private var cardFill: Color {
        if isHighlighted { return tint.opacity(0.38) }
        if meeting.isHappening { return tint.opacity(0.28) }
        return tint.opacity(0.16)
    }

    private var cardStroke: Color {
        if isHighlighted { return tint.opacity(0.90) }
        return tint.opacity(0.35)
    }

    private var timeForeground: Color {
        if meeting.isPast && !isHighlighted { return Theme.muted }
        return Theme.primaryText
    }

    private var titleForeground: Color {
        if meeting.isPast && !isHighlighted { return Theme.muted }
        return Theme.primaryText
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

private struct JiraIssueRow: View {
    let issue: JiraIssue
    var isHighlighted: Bool = false
    let onOpen: () -> Void
    let onAddComment: () -> Void
    let onChangeStatus: () -> Void

    private var statusColor: Color {
        Theme.jiraStatusColor(status: issue.status, category: issue.statusCategory)
    }

    var body: some View {
        // Top: key | status | summary. Activity spans under key+status (room under the pill).
        HStack(alignment: .top, spacing: JiraSprintColumns.spacing) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .center, spacing: JiraSprintColumns.spacing) {
                    Text(issue.key)
                        .font(.system(size: 11, weight: .semibold).monospaced())
                        .foregroundStyle(Theme.jiraTicketKey)
                        .lineLimit(1)
                        .frame(width: JiraSprintColumns.keyWidth, alignment: .leading)

                    Text(issue.status)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(statusColor)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(
                            Capsule(style: .continuous)
                                .fill(statusColor.opacity(0.16))
                        )
                        .lineLimit(1)
                        .frame(width: JiraSprintColumns.statusWidth, alignment: .leading)
                }

                Text(issue.activityLine)
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(width: JiraSprintColumns.metaWidth, alignment: .leading)

            Text(issue.summary)
                .font(.system(size: 11, weight: .regular))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .truncationMode(.tail)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isHighlighted ? Theme.hoverFill : Color.clear)
        )
        .onTapGesture(perform: onOpen)
        .contextMenu {
            Button("Open in Jira", action: onOpen)
            Button("Add comment…", action: onAddComment)
            Divider()
            Button("Change status…", action: onChangeStatus)
        }
    }
}
