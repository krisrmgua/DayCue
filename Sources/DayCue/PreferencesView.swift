import SwiftUI
import ServiceManagement

enum PreferencesPane: String, CaseIterable, Identifiable {
    case appearance
    case meetings
    case dayStrip
    case calendars
    case jira
    case general

    var id: String { rawValue }

    var title: String {
        switch self {
        case .appearance: return "Appearance"
        case .meetings: return "Meetings"
        case .dayStrip: return "Day strip"
        case .calendars: return "Calendars"
        case .jira: return "Jira"
        case .general: return "General"
        }
    }

    var systemImage: String {
        switch self {
        case .appearance: return "paintbrush.fill"
        case .meetings: return "calendar.badge.clock"
        case .dayStrip: return "chart.bar.xaxis"
        case .calendars: return "calendar"
        case .jira: return "ticket.fill"
        case .general: return "gearshape.fill"
        }
    }
}

struct PreferencesView: View {
    @ObservedObject var store: CalendarStore
    @ObservedObject var jiraStore: JiraStore
    var initialPane: PreferencesPane = .appearance

    @State private var selectedPane: PreferencesPane = .appearance
    @State private var cueMinutes: Int = Prefs.cueMinutesBefore
    @State private var launchAtLogin: Bool = Prefs.launchAtLogin
    @State private var showTimeline: Bool = Prefs.showTimeline
    @State private var floatingTimelineEnabled: Bool = Prefs.floatingTimelineEnabled
    @State private var workdayStartHour: Int = Prefs.workdayStartHour
    @State private var workdayEndHour: Int = Prefs.workdayEndHour
    @State private var cueEnabled: Bool = Prefs.cueEnabled
    @State private var alertEnabled: Bool = Prefs.alertEnabled
    @State private var alertMinutes: Int = Prefs.alertMinutesBefore
    @State private var alertSound: AlertSound = Prefs.alertSound
    @State private var alertRepeatCount: Int = Prefs.alertRepeatCount
    @State private var menuBarIcon: MenuBarIconChoice = Prefs.menuBarIcon
    @State private var menuBarIconWhite: Bool = Prefs.menuBarIconWhite
    @State private var menuBarIconDarkBackground: Bool = Prefs.menuBarIconDarkBackground
    @State private var menuBarIconFlashCue: Bool = Prefs.menuBarIconFlashCue
    @State private var menuBarIconFlashInMeeting: Bool = Prefs.menuBarIconFlashInMeeting
    @State private var showTimelineZoomIcon: Bool = Prefs.showTimelineZoomIcon
    @State private var jiraEnabled: Bool = Prefs.jiraEnabled
    @State private var jiraAccountEmail: String = Prefs.jiraAccountEmail
    @State private var jiraSiteURL: String = Prefs.jiraSiteURL
    @State private var jiraTicketSource: JiraTicketSource = Prefs.jiraTicketSource
    @State private var jiraCustomJQL: String = Prefs.jiraCustomJQL
    @State private var jiraAssignedToMeOnly: Bool = Prefs.jiraAssignedToMeOnly
    @State private var jiraMaxIssues: Int = Prefs.jiraMaxIssues
    @State private var jiraTestResult: String?
    @State private var jiraTesting = false
    @State private var jiraTokenDraft = ""
    @State private var jiraTokenSaveMessage: String?
    @State private var enabledByCalendar: [String: Bool] = [:]
    @State private var alertsByCalendar: [String: Bool] = [:]
    /// Bumps when a color override changes so ColorPicker / Reset refresh.
    @State private var colorRevision: Int = 0
    @State private var appearance: DayCueAppearance = Prefs.appearance

    private let iconColumns = [GridItem(.adaptive(minimum: 72), spacing: 10)]
    private let appearanceColumns = [GridItem(.adaptive(minimum: 108), spacing: 10)]

    var body: some View {
        NavigationSplitView {
            List(PreferencesPane.allCases, selection: $selectedPane) { pane in
                Label(pane.title, systemImage: pane.systemImage)
                    .tag(pane)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 160, ideal: 180, max: 220)
        } detail: {
            Form {
                switch selectedPane {
                case .appearance:
                    appearanceSections
                case .meetings:
                    meetingsSections
                case .dayStrip:
                    dayStripSections
                case .calendars:
                    calendarsSections
                case .jira:
                    jiraSections
                case .general:
                    generalSections
                }
            }
            .formStyle(.grouped)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(minWidth: 680, idealWidth: 760, minHeight: 520)
        .frame(maxWidth: 920, maxHeight: 900)
        .onAppear {
            selectedPane = initialPane
            reloadFromPrefs()
        }
        .onChange(of: store.calendars) { _ in
            syncCalendarToggles()
        }
        .onReceive(NotificationCenter.default.publisher(for: .dayCueAppearanceChanged)) { _ in
            appearance = Prefs.appearance
        }
        .onReceive(NotificationCenter.default.publisher(for: .dayCueSelectPreferencesPane)) { note in
            if let raw = note.object as? String,
               let pane = PreferencesPane(rawValue: raw) {
                selectedPane = pane
            } else if let pane = note.object as? PreferencesPane {
                selectedPane = pane
            }
        }
    }

    // MARK: - Panes

    @ViewBuilder
    private var appearanceSections: some View {
        Section {
            LazyVGrid(columns: appearanceColumns, spacing: 10) {
                ForEach(DayCueAppearance.allCases) { choice in
                    appearanceCell(choice)
                }
            }
            .padding(.vertical, 4)
        } header: {
            Text("Popover appearance")
        } footer: {
            sectionFooter("Applies to the menu popover, floating day strip, and hover cards. Native macOS is the default.")
        }

        Section {
            VStack(alignment: .leading, spacing: 12) {
                Toggle("White menu bar icon", isOn: $menuBarIconWhite)
                    .onChange(of: menuBarIconWhite) { newValue in
                        Prefs.menuBarIconWhite = newValue
                        if !Prefs.menuBarIconUsesMonochromeGlyph {
                            menuBarIconFlashCue = false
                            menuBarIconFlashInMeeting = false
                        }
                    }

                Toggle("Dark menu-bar background", isOn: $menuBarIconDarkBackground)
                    .onChange(of: menuBarIconDarkBackground) { newValue in
                        Prefs.menuBarIconDarkBackground = newValue
                        if !Prefs.menuBarIconUsesMonochromeGlyph {
                            menuBarIconFlashCue = false
                            menuBarIconFlashInMeeting = false
                        }
                    }

                if menuBarIconWhite || menuBarIconDarkBackground {
                    Toggle("Flash icon with meeting cue", isOn: $menuBarIconFlashCue)
                        .onChange(of: menuBarIconFlashCue) { Prefs.menuBarIconFlashCue = $0 }
                        .padding(.leading, 4)

                    Toggle("Pulse icon during meetings", isOn: $menuBarIconFlashInMeeting)
                        .onChange(of: menuBarIconFlashInMeeting) { Prefs.menuBarIconFlashInMeeting = $0 }
                        .padding(.leading, 4)
                }

                LazyVGrid(columns: iconColumns, spacing: 10) {
                    ForEach(MenuBarIconChoice.allCases) { choice in
                        iconCell(choice)
                    }
                }
            }
            .padding(.vertical, 4)
        } header: {
            Text("Menu bar icon")
        } footer: {
            sectionFooter(
                menuBarIconWhite || menuBarIconDarkBackground
                    ? "Dark menu-bar background draws a soft black capsule behind the glyph (same idea as Repoes Sweep) and uses the white set for contrast. Cue flash: orange while the floating cue is up before start, red once started. Meeting pulse: yellow ↔ green while a meeting is in progress and the cue is closed. Picker tiles stay in color so you can tell them apart."
                    : "White menu bar icon uses the white glyph set. Dark menu-bar background adds a soft black capsule behind the icon. The choices below stay in color so you can tell them apart."
            )
        }
    }

    @ViewBuilder
    private var meetingsSections: some View {
        Section {
            Toggle("Show floating cue before meetings", isOn: $cueEnabled)
                .onChange(of: cueEnabled) { Prefs.cueEnabled = $0 }

            LabeledContent("Cue appears") {
                HStack(spacing: 8) {
                    Text("\(cueMinutes) min before")
                        .monospacedDigit()
                        .foregroundStyle(cueEnabled ? Color.primary : Theme.muted)
                    Stepper("", value: $cueMinutes, in: 1...60)
                        .labelsHidden()
                        .fixedSize()
                }
                .disabled(!cueEnabled)
            }
            .onChange(of: cueMinutes) { Prefs.cueMinutesBefore = $0 }

            Button("Reset cue window position") {
                Prefs.countdownOrigin = nil
            }
            .help("Next cue will appear centered under the menu bar")
        } header: {
            Text("Meeting cue")
        } footer: {
            sectionFooter("Tiny always-on-top window with the meeting name and countdown. Drag it; DayCue remembers where you left it.")
        }

        Section {
            Toggle("Play alert sound", isOn: $alertEnabled)
                .onChange(of: alertEnabled) { Prefs.alertEnabled = $0 }

            LabeledContent("Alert") {
                HStack(spacing: 8) {
                    Text(alertMinutes == 0 ? "at start" : "\(alertMinutes) min before")
                        .monospacedDigit()
                        .foregroundStyle(alertEnabled ? Color.primary : Theme.muted)
                    Stepper("", value: $alertMinutes, in: 0...10)
                        .labelsHidden()
                        .fixedSize()
                }
                .disabled(!alertEnabled)
            }
            .onChange(of: alertMinutes) { Prefs.alertMinutesBefore = $0 }

            LabeledContent("Repeat") {
                HStack(spacing: 8) {
                    Text("\(alertRepeatCount)×")
                        .monospacedDigit()
                        .foregroundStyle(alertEnabled ? Color.primary : Theme.muted)
                    Stepper("", value: $alertRepeatCount, in: 1...10)
                        .labelsHidden()
                        .fixedSize()
                }
                .disabled(!alertEnabled)
            }
            .onChange(of: alertRepeatCount) { Prefs.alertRepeatCount = $0 }

            Picker("Sound", selection: $alertSound) {
                ForEach(AlertSound.allCases) { sound in
                    Text(sound.title).tag(sound)
                }
            }
            .disabled(!alertEnabled)
            .onChange(of: alertSound) { Prefs.alertSound = $0 }

            Button("Play sound") {
                alertSound.play(times: alertRepeatCount)
            }
            .disabled(!alertEnabled)
        } header: {
            Text("Meeting alert")
        } footer: {
            sectionFooter("Plays the chosen sound back-to-back when a meeting is about to start. 0 minutes means at the start time. Default sound is Hero.")
        }
    }

    @ViewBuilder
    private var dayStripSections: some View {
        Section {
            Toggle("Show day strip in menu", isOn: $showTimeline)
                .onChange(of: showTimeline) { Prefs.showTimeline = $0 }

            Toggle("Floating day strip (always on top)", isOn: $floatingTimelineEnabled)
                .onChange(of: floatingTimelineEnabled) { Prefs.floatingTimelineEnabled = $0 }

            Picker("Workday start", selection: $workdayStartHour) {
                ForEach(5..<14, id: \.self) { hour in
                    Text(hourLabel(hour)).tag(hour)
                }
            }
            .onChange(of: workdayStartHour) { newValue in
                Prefs.workdayStartHour = newValue
                if Prefs.workdayEndHour <= newValue {
                    workdayEndHour = min(23, newValue + 1)
                    Prefs.workdayEndHour = workdayEndHour
                }
            }

            Picker("Workday end", selection: $workdayEndHour) {
                ForEach((workdayStartHour + 1)..<24, id: \.self) { hour in
                    Text(hourLabel(hour)).tag(hour)
                }
            }
            .onChange(of: workdayEndHour) { Prefs.workdayEndHour = $0 }

            Toggle("Zoom icon in pills", isOn: $showTimelineZoomIcon)
                .onChange(of: showTimelineZoomIcon) { Prefs.showTimelineZoomIcon = $0 }

            Button("Reset floating strip position") {
                Prefs.floatingTimelineOrigin = nil
                NotificationCenter.default.post(name: .dayCueFloatingTimelineChanged, object: "reposition")
            }
            .help("Places the floating strip under the menu bar")
            .disabled(!floatingTimelineEnabled)
        } header: {
            Text("Day strip")
        } footer: {
            sectionFooter("Pills fill with each calendar’s color. With Zoom icon on, Zoom meetings fill blue and show a white camera. The floating strip stays on top of other windows; drag to move. Turn the toggle off to hide it.")
        }
    }

    @ViewBuilder
    private var calendarsSections: some View {
        Section {
            if store.calendars.isEmpty {
                Text(CalendarStore.isAuthorized(store.authStatus)
                     ? "No calendars found."
                     : "Grant Calendar access to choose calendars.")
                    .foregroundStyle(Theme.muted)
                    .font(.system(size: 12))
            } else {
                ForEach(store.calendars) { cal in
                    HStack(spacing: 10) {
                        Toggle(isOn: calendarBinding(for: cal.id)) {
                            Text(cal.name)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 4)

                        Toggle(isOn: calendarAlertBinding(for: cal.id)) {
                            Image(systemName: (alertsByCalendar[cal.id] ?? true) ? "bell.fill" : "bell.slash.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle((alertsByCalendar[cal.id] ?? true) ? Theme.accent : Theme.muted)
                                .frame(width: 22, height: 22)
                                .contentShape(Rectangle())
                        }
                        .toggleStyle(.button)
                        .buttonStyle(.plain)
                        .disabled(!(enabledByCalendar[cal.id] ?? Prefs.isCalendarEnabled(cal.id)))
                        .help("Alerts for this calendar — floating cue, alert sound, and in-meeting icon pulse")
                        .accessibilityLabel("Alerts for \(cal.name)")

                        ColorPicker(
                            "",
                            selection: calendarColorBinding(for: cal),
                            supportsOpacity: false
                        )
                        .labelsHidden()
                        .frame(width: 36)

                        if Prefs.hasCalendarColorOverride(cal.id) {
                            Button("Reset") {
                                Prefs.clearCalendarColor(cal.id)
                                colorRevision += 1
                            }
                            .buttonStyle(.borderless)
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.muted)
                            .help("Use Calendar.app’s color again")
                        }
                    }
                }
            }
        } header: {
            Text("Calendars")
        } footer: {
            sectionFooter("Toggle calendars on/off, mute the bell to skip cue/alerts for that calendar, and pick a day-strip color. Reset restores Calendar.app’s color.")
        }
    }

    @ViewBuilder
    private var jiraSections: some View {
        Section {
            Toggle("Show Jira tickets in menu", isOn: $jiraEnabled)
                .onChange(of: jiraEnabled) { Prefs.jiraEnabled = $0 }
        } header: {
            Text("Jira")
        } footer: {
            sectionFooter("Uses an Atlassian API token (not OAuth). Create one at id.atlassian.com → Security → API tokens.")
        }

        if jiraEnabled {
            Section {
                TextField("Email", text: $jiraAccountEmail)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: jiraAccountEmail) { Prefs.jiraAccountEmail = $0 }

                TextField("Site URL", text: $jiraSiteURL)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: jiraSiteURL) { Prefs.jiraSiteURL = $0 }
            } header: {
                Text("Account")
            } footer: {
                sectionFooter("Example site: https://your-site.atlassian.net")
            }

            Section {
                Picker("Show tickets from", selection: $jiraTicketSource) {
                    ForEach(JiraTicketSource.allCases) { source in
                        Text(source.title).tag(source)
                    }
                }
                .onChange(of: jiraTicketSource) { Prefs.jiraTicketSource = $0 }

                Text(jiraTicketSource.detail)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)

                if jiraTicketSource == .customJQL {
                    TextEditor(text: $jiraCustomJQL)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(minHeight: 72, maxHeight: 120)
                        .onChange(of: jiraCustomJQL) { Prefs.jiraCustomJQL = $0 }
                }

                if jiraTicketSource == .activeSprint {
                    Toggle("Only issues assigned to me", isOn: $jiraAssignedToMeOnly)
                        .onChange(of: jiraAssignedToMeOnly) { Prefs.jiraAssignedToMeOnly = $0 }
                }

                Stepper(value: $jiraMaxIssues, in: 3...30) {
                    Text("Max issues: \(jiraMaxIssues)")
                }
                .onChange(of: jiraMaxIssues) { Prefs.jiraMaxIssues = $0 }
            } header: {
                Text("Ticket list")
            } footer: {
                if jiraTicketSource == .customJQL {
                    sectionFooter("Paste any valid JQL. Example: project = DEMO AND assignee = currentUser() AND resolution = Unresolved ORDER BY updated DESC")
                }
            }

            Section {
                let email = jiraAccountEmail.trimmingCharacters(in: .whitespacesAndNewlines)
                let hasToken = JiraKeychain.hasToken(account: email)

                SecureField(hasToken ? "New token" : "API token", text: $jiraTokenDraft)
                    .textFieldStyle(.roundedBorder)

                Button(hasToken ? "Update token" : "Save token") {
                    let err = JiraKeychain.saveToken(jiraTokenDraft, account: jiraAccountEmail)
                    if let err {
                        jiraTokenSaveMessage = err
                    } else {
                        jiraTokenDraft = ""
                        jiraTokenSaveMessage = hasToken ? "Token updated." : "Token saved."
                        NotificationCenter.default.post(name: .dayCueJiraChanged, object: nil)
                    }
                }
                .disabled(
                    jiraTokenDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || email.isEmpty
                )

                if hasToken {
                    Button("Clear saved token", role: .destructive) {
                        JiraKeychain.clearSavedToken()
                        jiraTokenDraft = ""
                        jiraTokenSaveMessage = "Token cleared."
                        NotificationCenter.default.post(name: .dayCueJiraChanged, object: nil)
                    }
                }

                if let jiraTokenSaveMessage {
                    Text(jiraTokenSaveMessage)
                        .foregroundStyle(tokenMessageColor(jiraTokenSaveMessage))
                } else {
                    Text(hasToken
                         ? "Token on disk for \(email)."
                         : "No token saved yet.")
                        .foregroundStyle(hasToken ? Theme.todayGreen : Theme.muted)
                }
            } header: {
                Text("API token")
            } footer: {
                sectionFooter("Stored under Application Support/DayCue (not Keychain), so rebuilds do not re-prompt.")
            }

            Section {
                Button(jiraTesting ? "Testing…" : "Test connection") {
                    jiraTesting = true
                    jiraTestResult = nil
                    Task {
                        let result = await jiraStore.testConnection()
                        await MainActor.run {
                            jiraTestResult = result
                            jiraTesting = false
                        }
                        await jiraStore.refresh()
                    }
                }
                .disabled(
                    jiraTesting
                        || jiraAccountEmail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                )

                if let jiraTestResult {
                    Text(jiraTestResult)
                        .foregroundStyle(jiraTestResult.hasPrefix("OK") ? Theme.todayGreen : Theme.brandCoral)
                }
                if let status = jiraStore.connectionStatus {
                    Text(status)
                        .foregroundStyle(Theme.muted)
                }
                if let err = jiraStore.lastError {
                    Text(err)
                        .foregroundStyle(Theme.brandCoral)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } header: {
                Text("Connection")
            } footer: {
                sectionFooter("Tickets refresh when the menu opens, on Refresh, and about every 3 minutes.")
            }
        }
    }

    @ViewBuilder
    private var generalSections: some View {
        Section {
            Toggle("Launch at login", isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) { enabled in
                    Prefs.launchAtLogin = enabled
                    setLaunchAtLogin(enabled)
                }
        } header: {
            Text("General")
        }
    }

    // MARK: - Helpers

    /// Form footers in a split-view detail default to trailing wrap; force leading.
    private func sectionFooter(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func reloadFromPrefs() {
        cueMinutes = Prefs.cueMinutesBefore
        launchAtLogin = Prefs.launchAtLogin
        showTimeline = Prefs.showTimeline
        floatingTimelineEnabled = Prefs.floatingTimelineEnabled
        workdayStartHour = Prefs.workdayStartHour
        workdayEndHour = Prefs.workdayEndHour
        cueEnabled = Prefs.cueEnabled
        alertEnabled = Prefs.alertEnabled
        alertMinutes = Prefs.alertMinutesBefore
        alertSound = Prefs.alertSound
        alertRepeatCount = Prefs.alertRepeatCount
        menuBarIcon = Prefs.menuBarIcon
        menuBarIconWhite = Prefs.menuBarIconWhite
        menuBarIconDarkBackground = Prefs.menuBarIconDarkBackground
        menuBarIconFlashCue = Prefs.menuBarIconFlashCue
        menuBarIconFlashInMeeting = Prefs.menuBarIconFlashInMeeting
        showTimelineZoomIcon = Prefs.showTimelineZoomIcon
        jiraEnabled = Prefs.jiraEnabled
        jiraAccountEmail = Prefs.jiraAccountEmail
        jiraSiteURL = Prefs.jiraSiteURL
        jiraTicketSource = Prefs.jiraTicketSource
        jiraCustomJQL = Prefs.jiraCustomJQL
        jiraAssignedToMeOnly = Prefs.jiraAssignedToMeOnly
        jiraMaxIssues = Prefs.jiraMaxIssues
        appearance = Prefs.appearance
        syncCalendarToggles()
    }

    private func appearanceCell(_ choice: DayCueAppearance) -> some View {
        let selected = appearance == choice
        let colors = choice.previewColors
        return Button {
            appearance = choice
            Prefs.appearance = choice
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(colors.surface)
                        .frame(height: 52)
                    HStack(spacing: 4) {
                        Capsule().fill(colors.accent).frame(width: 22, height: 6)
                        Capsule().fill(colors.secondary).frame(width: 14, height: 6)
                        Spacer(minLength: 0)
                    }
                    .padding(10)
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(
                            selected ? Theme.accent : Color.primary.opacity(0.12),
                            lineWidth: selected ? 2.5 : 1
                        )
                )

                Text(choice.title)
                    .font(.system(size: 10, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Theme.accent : Theme.muted)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: 28, alignment: .top)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
        .help(choice.title)
    }

    private func calendarBinding(for id: String) -> Binding<Bool> {
        Binding(
            get: { enabledByCalendar[id] ?? Prefs.isCalendarEnabled(id) },
            set: { enabled in
                enabledByCalendar[id] = enabled
                Prefs.setCalendarEnabled(id, enabled: enabled)
            }
        )
    }

    private func calendarAlertBinding(for id: String) -> Binding<Bool> {
        Binding(
            get: { alertsByCalendar[id] ?? Prefs.isCalendarAlertEnabled(id) },
            set: { enabled in
                alertsByCalendar[id] = enabled
                Prefs.setCalendarAlertEnabled(id, enabled: enabled)
            }
        )
    }

    private func calendarColorBinding(for cal: DayCueCalendar) -> Binding<Color> {
        Binding(
            get: {
                _ = colorRevision
                return Prefs.resolvedCalendarTint(id: cal.id, system: cal.systemTint).color
            },
            set: { newColor in
                Prefs.setCalendarColor(cal.id, tint: CalendarTint(color: newColor))
                colorRevision += 1
            }
        )
    }

    private func syncCalendarToggles() {
        var enabled: [String: Bool] = [:]
        var alerts: [String: Bool] = [:]
        for cal in store.calendars {
            enabled[cal.id] = Prefs.isCalendarEnabled(cal.id)
            alerts[cal.id] = Prefs.isCalendarAlertEnabled(cal.id)
        }
        enabledByCalendar = enabled
        alertsByCalendar = alerts
        colorRevision += 1
    }

    private func iconCell(_ choice: MenuBarIconChoice) -> some View {
        let selected = menuBarIcon == choice
        return Button {
            menuBarIcon = choice
            Prefs.menuBarIcon = choice
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.black.opacity(0.85))
                        .frame(width: 64, height: 64)
                    if let img = MenuBarIcon.previewImage(choice: choice) {
                        Image(nsImage: img)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .frame(width: 40, height: 40)
                    } else {
                        Image(systemName: "calendar")
                            .foregroundStyle(Theme.neonTeal)
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(
                            selected
                                ? LinearGradient(colors: [Theme.neonBlue, Theme.neonTeal], startPoint: .topLeading, endPoint: .bottomTrailing)
                                : LinearGradient(colors: [Color.primary.opacity(0.12)], startPoint: .top, endPoint: .bottom),
                            lineWidth: selected ? 2.5 : 1
                        )
                )

                Text(choice.title)
                    .font(.system(size: 9, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Theme.neonTeal : Theme.muted)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(height: 24)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .help(choice.title)
    }

    private func hourLabel(_ hour: Int) -> String {
        let h = hour % 12 == 0 ? 12 : hour % 12
        let suffix = hour < 12 ? "AM" : "PM"
        return "\(h) \(suffix)"
    }

    private func tokenMessageColor(_ message: String) -> Color {
        let lower = message.lowercased()
        if message.hasSuffix(".")
            && !lower.contains("fail")
            && !lower.contains("empty")
            && !lower.contains("set ") {
            return Theme.todayGreen
        }
        return Theme.brandCoral
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            // Best-effort
        }
    }
}

final class PreferencesWindowController {
    private var window: NSWindow?

    func show(store: CalendarStore, jiraStore: JiraStore, pane: PreferencesPane = .appearance) {
        if let window, window.isVisible {
            NotificationCenter.default.post(
                name: .dayCueSelectPreferencesPane,
                object: pane.rawValue
            )
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let hosting = NSHostingController(
            rootView: PreferencesView(store: store, jiraStore: jiraStore, initialPane: pane)
        )
        let win = NSWindow(contentViewController: hosting)
        win.title = "DayCue Preferences"
        win.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        win.setContentSize(NSSize(width: 760, height: 580))
        win.minSize = NSSize(width: 680, height: 480)
        win.center()
        win.isReleasedWhenClosed = false
        win.level = .floating
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window = win
    }
}
