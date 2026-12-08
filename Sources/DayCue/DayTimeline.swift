import SwiftUI

/// Configurable workday strip with meeting pills and a live now needle.
struct DayTimeline: View {
    let meetings: [Meeting]
    var startHour: Int = Prefs.workdayStartHour
    var endHour: Int = Prefs.workdayEndHour

    private var totalMinutes: CGFloat {
        CGFloat(max(1, endHour - startHour) * 60)
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            timeline(now: context.date)
        }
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

                    ForEach(visibleMeetings) { meeting in
                        let frame = pillFrame(for: meeting, width: w, height: h)
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(Color.black.opacity(0.35))
                            .overlay(
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .strokeBorder(Theme.timelineStroke.opacity(0.85), lineWidth: 1)
                            )
                            .frame(width: max(3, frame.width), height: frame.height)
                            .offset(x: frame.minX, y: frame.minY)
                            .help("\(meeting.title)\n\(meeting.timeRangeLabel)")
                    }

                    if let nowX = nowX(now: now, width: w) {
                        Path { path in
                            path.move(to: CGPoint(x: nowX, y: 2))
                            path.addLine(to: CGPoint(x: nowX, y: h))
                        }
                        .stroke(Theme.accent, lineWidth: 1.5)

                        Circle()
                            .fill(Theme.accent)
                            .frame(width: 6, height: 6)
                            .offset(x: nowX - 3, y: -1)
                    }
                }
            }
            .frame(height: 28)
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

    private func pillFrame(for meeting: Meeting, width: CGFloat, height: CGFloat) -> CGRect {
        let startMin = clampedMinutes(meeting.start)
        let endMin = max(startMin + 5, clampedMinutes(meeting.end))
        let x = startMin / totalMinutes * width
        let w = (endMin - startMin) / totalMinutes * width
        let pillH: CGFloat = 14
        let y = (height - pillH) / 2
        return CGRect(x: x, y: y, width: w, height: pillH)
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
}
