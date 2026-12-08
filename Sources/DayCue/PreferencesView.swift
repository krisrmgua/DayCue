import SwiftUI
import ServiceManagement

struct PreferencesView: View {
    @State private var cueMinutes: Int = Prefs.cueMinutesBefore
    @State private var launchAtLogin: Bool = Prefs.launchAtLogin
    @State private var showTimeline: Bool = Prefs.showTimeline
    @State private var workdayStartHour: Int = Prefs.workdayStartHour
    @State private var workdayEndHour: Int = Prefs.workdayEndHour
    @State private var cueEnabled: Bool = Prefs.cueEnabled

    var body: some View {
        Form {
            Section {
                Toggle("Show floating cue before meetings", isOn: $cueEnabled)
                    .onChange(of: cueEnabled) { Prefs.cueEnabled = $0 }

                HStack {
                    Text("Cue appears")
                    Spacer()
                    Stepper(value: $cueMinutes, in: 1...60) {
                        Text("\(cueMinutes) min before")
                            .monospacedDigit()
                    }
                    .disabled(!cueEnabled)
                    .onChange(of: cueMinutes) { Prefs.cueMinutesBefore = $0 }
                }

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
                Toggle("Show 9–5 day strip in menu", isOn: $showTimeline)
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
            } header: {
                Text("Day strip")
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
        .frame(width: 420, height: 380)
        .onAppear {
            cueMinutes = Prefs.cueMinutesBefore
            launchAtLogin = Prefs.launchAtLogin
            showTimeline = Prefs.showTimeline
            workdayStartHour = Prefs.workdayStartHour
            workdayEndHour = Prefs.workdayEndHour
            cueEnabled = Prefs.cueEnabled
        }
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

    func show() {
        if let window, window.isVisible {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let hosting = NSHostingController(rootView: PreferencesView())
        let win = NSWindow(contentViewController: hosting)
        win.title = "DayCue Preferences"
        win.styleMask = [.titled, .closable, .miniaturizable]
        win.setContentSize(NSSize(width: 420, height: 380))
        win.center()
        win.isReleasedWhenClosed = false
        win.level = .floating
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window = win
    }
}
