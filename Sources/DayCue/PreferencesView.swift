import SwiftUI
import ServiceManagement

struct PreferencesView: View {
    @ObservedObject var store: CalendarStore

    @State private var cueMinutes: Int = Prefs.cueMinutesBefore
    @State private var launchAtLogin: Bool = Prefs.launchAtLogin
    @State private var showTimeline: Bool = Prefs.showTimeline
    @State private var workdayStartHour: Int = Prefs.workdayStartHour
    @State private var workdayEndHour: Int = Prefs.workdayEndHour
    @State private var cueEnabled: Bool = Prefs.cueEnabled
    @State private var menuBarIcon: MenuBarIconChoice = Prefs.menuBarIcon
    @State private var enabledByCalendar: [String: Bool] = [:]
    /// Bumps when a color override changes so ColorPicker / Reset refresh.
    @State private var colorRevision: Int = 0

    private let iconColumns = [GridItem(.adaptive(minimum: 72), spacing: 10)]

    var body: some View {
        Form {
            Section {
                LazyVGrid(columns: iconColumns, spacing: 10) {
                    ForEach(MenuBarIconChoice.allCases) { choice in
                        iconCell(choice)
                    }
                }
                .padding(.vertical, 4)
            } header: {
                Text("Menu bar icon")
            } footer: {
                Text("Pick a colorful DayCue glyph for the menu bar.")
            }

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
                Text("Tiny always-on-top window with the meeting name and countdown. Drag it; DayCue remembers where you left it.")
            }

            Section {
                Toggle("Show day strip in menu", isOn: $showTimeline)
                    .onChange(of: showTimeline) { Prefs.showTimeline = $0 }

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

                outlineColorRow(
                    title: "Zoom outline",
                    selection: zoomOutlineBinding,
                    showsReset: Prefs.hasZoomOutlineOverride,
                    onReset: {
                        Prefs.resetZoomOutline()
                        colorRevision += 1
                    }
                )

                outlineColorRow(
                    title: "Non-Zoom outline",
                    selection: nonZoomOutlineBinding,
                    showsReset: Prefs.hasNonZoomOutlineOverride,
                    onReset: {
                        Prefs.resetNonZoomOutline()
                        colorRevision += 1
                    }
                )
            } header: {
                Text("Day strip")
            } footer: {
                Text("Pills fill with each calendar’s color. Outlines mark Zoom vs non-Zoom meetings.")
            }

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
                Text("Toggle calendars on/off and pick a fill color for the day strip. Reset restores Calendar.app’s color.")
            }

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
        .formStyle(.grouped)
        .frame(width: 480, height: 720)
        .onAppear {
            cueMinutes = Prefs.cueMinutesBefore
            launchAtLogin = Prefs.launchAtLogin
            showTimeline = Prefs.showTimeline
            workdayStartHour = Prefs.workdayStartHour
            workdayEndHour = Prefs.workdayEndHour
            cueEnabled = Prefs.cueEnabled
            menuBarIcon = Prefs.menuBarIcon
            syncCalendarToggles()
        }
        .onChange(of: store.calendars) { _ in
            syncCalendarToggles()
        }
    }

    private func outlineColorRow(
        title: String,
        selection: Binding<Color>,
        showsReset: Bool,
        onReset: @escaping () -> Void
    ) -> some View {
        LabeledContent(title) {
            HStack(spacing: 8) {
                ColorPicker(title, selection: selection, supportsOpacity: false)
                    .labelsHidden()
                    .frame(width: 44, height: 24)
                if showsReset {
                    Button("Reset", action: onReset)
                        .buttonStyle(.borderless)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.muted)
                }
            }
        }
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

    private var zoomOutlineBinding: Binding<Color> {
        Binding(
            get: {
                _ = colorRevision
                return Prefs.zoomOutlineTint.color
            },
            set: { newColor in
                Prefs.zoomOutlineTint = CalendarTint(color: newColor)
                colorRevision += 1
            }
        )
    }

    private var nonZoomOutlineBinding: Binding<Color> {
        Binding(
            get: {
                _ = colorRevision
                return Prefs.nonZoomOutlineTint.color
            },
            set: { newColor in
                Prefs.nonZoomOutlineTint = CalendarTint(color: newColor)
                colorRevision += 1
            }
        )
    }

    private func syncCalendarToggles() {
        var map: [String: Bool] = [:]
        for cal in store.calendars {
            map[cal.id] = Prefs.isCalendarEnabled(cal.id)
        }
        enabledByCalendar = map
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

    func show(store: CalendarStore) {
        if let window, window.isVisible {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let hosting = NSHostingController(rootView: PreferencesView(store: store))
        let win = NSWindow(contentViewController: hosting)
        win.title = "DayCue Preferences"
        win.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        win.setContentSize(NSSize(width: 480, height: 720))
        win.minSize = NSSize(width: 440, height: 520)
        win.center()
        win.isReleasedWhenClosed = false
        win.level = .floating
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window = win
    }
}
