import SwiftUI

/// Configurable workday strip with meeting pills and a live now needle.
/// Overlapping meetings stack into separate vertical lanes instead of covering each other.
struct DayTimeline: View {
    let meetings: [Meeting]
    @Binding var hoveredMeetingID: String?
    var startHour: Int = Prefs.workdayStartHour
    var endHour: Int = Prefs.workdayEndHour

    // Live UserDefaults so Preference toggles redraw without restart.
    @AppStorage(Prefs.Key.showTimelineZoomIcon) private var showTimelineZoomIcon = true

    private let pillHeight: CGFloat = 11
    private let laneGap: CGFloat = 2
    private let trackInset: CGFloat = 2

    private var totalMinutes: CGFloat {
        CGFloat(max(1, endHour - startHour) * 60)
    }

    private var laidOut: [LaidOutMeeting] {
        Self.assignLanes(visibleMeetings)
    }

    private var laneCount: Int {
        max(1, (laidOut.map(\.lane).max() ?? 0) + 1)
    }

    private var trackHeight: CGFloat {
        CGFloat(laneCount) * pillHeight
            + CGFloat(max(0, laneCount - 1)) * laneGap
            + trackInset * 2
    }

    private var appearanceID: String {
        "\(showTimelineZoomIcon)-\(startHour)-\(endHour)"
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            timeline(now: context.date)
        }
        // Bust TimelineView’s cache when appearance prefs change.
        .id(appearanceID)
    }

    private func timeline(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            hourLabels
            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height
                ZStack(alignment: .topLeading) {
                    ForEach(0...(endHour - startHour), id: \.self) { hourOffset in
                        let x = CGFloat(hourOffset) / CGFloat(max(1, endHour - startHour)) * w
                        Path { path in
                            path.move(to: CGPoint(x: x, y: 0))
                            path.addLine(to: CGPoint(x: x, y: h))
                        }
                        .stroke(Color.primary.opacity(0.12), lineWidth: 1)
                    }

                    ForEach(laidOut) { item in
                        let frame = pillFrame(for: item, width: w)
                        let highlighted = hoveredMeetingID == item.meeting.id
                        let calendarColor = item.meeting.calendarTint.color
                        let zoomStyled = showTimelineZoomIcon && item.meeting.isZoomMeeting
                        let fill = zoomStyled ? Theme.zoomBlue : calendarColor
                        let outline: Color? = zoomStyled ? calendarColor : nil
                        Color.clear
                            .frame(width: max(6, frame.width), height: frame.height + 4)
                            .overlay(alignment: .center) {
                                let pillW = max(3, frame.width)
                                let showZoomBadge = zoomStyled && pillW >= 12
                                ZStack {
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .fill(highlighted ? fill.opacity(0.95) : fill.opacity(0.78))
                                    if let outline {
                                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                                            .strokeBorder(
                                                highlighted ? outline : outline.opacity(0.95),
                                                lineWidth: highlighted ? 2.5 : 1.5
                                            )
                                    }
                                    if showZoomBadge {
                                        TimelineZoomBadge()
                                    }
                                }
                                .shadow(
                                    color: (highlighted && outline != nil) ? (outline?.opacity(0.45) ?? .clear) : .clear,
                                    radius: (highlighted && outline != nil) ? 3 : 0
                                )
                                .frame(width: pillW, height: pillHeight)
                                .scaleEffect(highlighted ? 1.04 : 1.0, anchor: .center)
                            }
                            .contentShape(Rectangle())
                            .offset(x: frame.minX, y: max(0, frame.minY - 2))
                            .onHover { hovering in
                                if hovering {
                                    hoveredMeetingID = item.meeting.id
                                } else if hoveredMeetingID == item.meeting.id {
                                    hoveredMeetingID = nil
                                }
                            }
                            .help("\(item.meeting.title)\n\(item.meeting.timeRangeLabel)")
                            .animation(.easeOut(duration: 0.12), value: highlighted)
                            .zIndex(highlighted ? 2 : 0)
                    }

                    if let nowX = nowX(now: now, width: w) {
                        Path { path in
                            path.move(to: CGPoint(x: nowX, y: 1))
                            path.addLine(to: CGPoint(x: nowX, y: h - 1))
                        }
                        .stroke(Theme.accent, lineWidth: 1.5)
                        .allowsHitTesting(false)

                        Circle()
                            .fill(Theme.accent)
                            .frame(width: 6, height: 6)
                            .offset(x: nowX - 3, y: -1)
                            .allowsHitTesting(false)
                    }
                }
            }
            .frame(height: trackHeight)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
        .padding(.horizontal, 10)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    private var hourLabels: some View {
        HStack(spacing: 0) {
            ForEach(startHour...endHour, id: \.self) { hour in
                Text(label(for: hour))
                    .font(.system(size: 9))
                    .foregroundStyle(Color.secondary)
                    .frame(
                        maxWidth: .infinity,
                        alignment: hour == startHour ? .leading : (hour == endHour ? .trailing : .center)
                    )
            }
        }
    }

    private func label(for hour: Int) -> String {
        let h = hour % 12 == 0 ? 12 : hour % 12
        let suffix = hour < 12 ? "AM" : "PM"
        return "\(h) \(suffix)"
    }

    private var visibleMeetings: [Meeting] {
        meetings.filter { overlapsWorkday($0) }
    }

    private func overlapsWorkday(_ meeting: Meeting) -> Bool {
        let cal = Calendar.current
        let day = cal.startOfDay(for: Date())
        guard let workStart = cal.date(bySettingHour: startHour, minute: 0, second: 0, of: day),
              let workEnd = cal.date(bySettingHour: endHour, minute: 0, second: 0, of: day) else {
            return false
        }
        return meeting.start < workEnd && meeting.end > workStart
    }

    private func pillFrame(for item: LaidOutMeeting, width: CGFloat) -> CGRect {
        let startMin = clampedMinutes(item.meeting.start)
        let endMin = max(startMin + 5, clampedMinutes(item.meeting.end))
        let x = startMin / totalMinutes * width
        let w = (endMin - startMin) / totalMinutes * width
        let y = trackInset + CGFloat(item.lane) * (pillHeight + laneGap)
        return CGRect(x: x, y: y, width: w, height: pillHeight)
    }

    private func clampedMinutes(_ date: Date) -> CGFloat {
        let cal = Calendar.current
        let comps = cal.dateComponents([.hour, .minute], from: date)
        let mins = CGFloat((comps.hour ?? 0) * 60 + (comps.minute ?? 0))
        let start = CGFloat(startHour * 60)
        let end = CGFloat(endHour * 60)
        return min(max(mins, start), end) - start
    }

    private func nowX(now: Date, width: CGFloat) -> CGFloat? {
        let cal = Calendar.current
        let comps = cal.dateComponents([.hour, .minute, .second], from: now)
        let mins = CGFloat((comps.hour ?? 0) * 60 + (comps.minute ?? 0)) + CGFloat(comps.second ?? 0) / 60
        let start = CGFloat(startHour * 60)
        let end = CGFloat(endHour * 60)
        guard mins >= start && mins <= end else { return nil }
        return (mins - start) / (end - start) * width
    }

    /// Greedy lane packing: earliest start first, place in the first lane that is free.
    private static func assignLanes(_ meetings: [Meeting]) -> [LaidOutMeeting] {
        let sorted = meetings.sorted { lhs, rhs in
            if lhs.start != rhs.start { return lhs.start < rhs.start }
            return lhs.end < rhs.end
        }

        // laneEnds[i] = end time of the last meeting placed in lane i
        var laneEnds: [Date] = []
        var result: [LaidOutMeeting] = []
        result.reserveCapacity(sorted.count)

        for meeting in sorted {
            var lane = 0
            while lane < laneEnds.count && laneEnds[lane] > meeting.start {
                lane += 1
            }
            if lane == laneEnds.count {
                laneEnds.append(meeting.end)
            } else {
                laneEnds[lane] = meeting.end
            }
            result.append(LaidOutMeeting(meeting: meeting, lane: lane))
        }
        return result
    }
}

private struct LaidOutMeeting: Identifiable {
    var id: String { meeting.id }
    let meeting: Meeting
    let lane: Int
}

/// Tiny white camera centered in Zoom pills (blue fill).
private struct TimelineZoomBadge: View {
    var body: some View {
        Image(systemName: "video.fill")
            .font(.system(size: 6, weight: .bold))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.35), radius: 0.4, y: 0.3)
            .accessibilityHidden(true)
    }
}
