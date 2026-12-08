import SwiftUI
import EventKit
import ServiceManagement

struct PopoverView: View {
    @ObservedObject var store: CalendarStore
    @State private var cueMinutes: Int = Prefs.cueMinutesBefore
    @State private var launchAtLogin: Bool = Prefs.launchAtLogin
    var onQuit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            content
            Divider()
            footer
        }
        .frame(width: Theme.popoverWidth)
        .onAppear {
            cueMinutes = Prefs.cueMinutesBefore
            launchAtLogin = Prefs.launchAtLogin
        }
    }

    private var header: some View {
        HStack {
            Label("Today", systemImage: "calendar")
                .font(.system(size: 13, weight: .semibold))
            Spacer()
            Text(dayLabel)
                .font(.system(size: 11))
                .foregroundStyle(Theme.muted)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var dayLabel: String {
        let f = DateFormatter()
        f.dateFormat = "EEE MMM d"
        return f.string(from: Date())
    }

    @ViewBuilder
    private var content: some View {
        if !CalendarStore.isAuthorized(store.authStatus) {
            VStack(alignment: .leading, spacing: 10) {
                Text(store.authError ?? "Calendar access needed.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Grant Calendar Access") {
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
            }
            .padding(14)
            .frame(minHeight: 120, alignment: .topLeading)
        } else if store.meetings.isEmpty {
            Text("No meetings today.")
                .font(.system(size: 12))
                .foregroundStyle(Theme.muted)
                .padding(14)
                .frame(maxWidth: .infinity, minHeight: 80, alignment: .leading)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(store.meetings) { meeting in
                        MeetingRow(meeting: meeting) {
                            openMeeting(meeting)
                        }
                    }
                }
                .padding(10)
            }
            .frame(maxHeight: 360)
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Cue before start")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.muted)
                Spacer()
                Stepper(value: $cueMinutes, in: 1...60) {
                    Text("\(cueMinutes) min")
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .frame(width: 48, alignment: .trailing)
                }
                .onChange(of: cueMinutes) { newValue in
                    Prefs.cueMinutesBefore = newValue
                }
            }

            Toggle("Launch at login", isOn: $launchAtLogin)
                .font(.system(size: 11))
                .toggleStyle(.checkbox)
                .onChange(of: launchAtLogin) { enabled in
                    Prefs.launchAtLogin = enabled
                    setLaunchAtLogin(enabled)
                }

            HStack {
                Button("Refresh") {
                    Task { await store.refresh() }
                }
                .buttonStyle(.borderless)
                .font(.system(size: 11))

                Spacer()

                Button("Quit DayCue") {
                    onQuit()
                }
                .buttonStyle(.borderless)
                .font(.system(size: 11))
                .foregroundStyle(.red.opacity(0.85))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func openMeeting(_ meeting: Meeting) {
        if let zoom = meeting.zoomURL {
            NSWorkspace.shared.open(zoom)
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            // Best-effort; app may not be in /Applications yet.
        }
    }
}

private struct MeetingRow: View {
    let meeting: Meeting
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(alignment: .top, spacing: 10) {
                Circle()
                    .fill(meeting.isHappening ? Theme.accent : Color.secondary.opacity(0.35))
                    .frame(width: 8, height: 8)
                    .padding(.top, 5)

                VStack(alignment: .leading, spacing: 2) {
                    Text(meeting.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                    HStack(spacing: 6) {
                        Text(meeting.timeRangeLabel)
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.muted)
                        if meeting.zoomURL != nil {
                            Text("Zoom")
                                .font(.system(size: 10, weight: .semibold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Theme.accent.opacity(0.15))
                                .foregroundStyle(Theme.accent)
                                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        }
                    }
                    Text(meeting.calendarName)
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.muted.opacity(0.85))
                }
                Spacer(minLength: 0)
                if meeting.zoomURL != nil {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.muted)
                        .padding(.top, 3)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(meeting.isHappening ? Theme.accent.opacity(0.08) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(meeting.zoomURL == nil)
        .opacity(meeting.zoomURL == nil ? 0.85 : 1)
        .help(meeting.zoomURL == nil ? "No Zoom link found" : "Open Zoom")
    }
}
