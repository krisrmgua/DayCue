import AppKit
import SwiftUI

/// Configurable workday strip with meeting pills and a live now needle.
/// Overlapping meetings stack into separate vertical lanes instead of covering each other.
struct DayTimeline: View {
    let meetings: [Meeting]
    /// Calendar day being shown — workday bounds + now needle use this (needle only when today).
    var day: Date = Date()
    @Binding var hoveredMeetingID: String?
    var startHour: Int = Prefs.workdayStartHour
    var endHour: Int = Prefs.workdayEndHour
    /// Tighter metrics for the always-on-top floating strip.
    var compact: Bool = false
    /// CSS-like hover card + click-to-open (floating strip).
    var showsRichTooltips: Bool = false

    // Live UserDefaults so Preference toggles redraw without restart.
    @AppStorage(Prefs.Key.showTimelineZoomIcon) private var showTimelineZoomIcon = true

    private var pillHeight: CGFloat { compact ? 7 : 11 }
    private var laneGap: CGFloat { compact ? 1 : 2 }
    private var trackInset: CGFloat { compact ? 1 : 2 }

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
        "\(showTimelineZoomIcon)-\(startHour)-\(endHour)-\(compact)-\(showsRichTooltips)"
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            timeline(now: context.date)
        }
        // Bust TimelineView’s cache when appearance prefs change.
        .id(appearanceID)
    }

    private func timeline(now: Date) -> some View {
        // Needle overlays the whole strip (hour labels + track), not just pill height.
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 4) {
                hourLabels
                TimelineTrack(
                    laidOut: laidOut,
                    day: day,
                    startHour: startHour,
                    endHour: endHour,
                    pillHeight: pillHeight,
                    laneGap: laneGap,
                    trackInset: trackInset,
                    totalMinutes: totalMinutes,
                    showTimelineZoomIcon: showTimelineZoomIcon,
                    showsRichTooltips: showsRichTooltips,
                    hoveredMeetingID: $hoveredMeetingID
                )
                .frame(height: trackHeight)
            }

            // Needle above labels+track; never participates in hit testing.
            nowNeedleOverlay(now: now)
                .allowsHitTesting(false)
        }
        .padding(.horizontal, compact ? 4 : 10)
        .padding(.vertical, compact ? 3 : 8)
        .background(
            RoundedRectangle(cornerRadius: compact ? 5 : 8, style: .continuous)
                .fill(Color.primary.opacity(compact ? 0.04 : 0.06))
        )
        .padding(.horizontal, compact ? 4 : 10)
        .padding(.top, compact ? 2 : 8)
        .padding(.bottom, compact ? 2 : 4)
    }

    @ViewBuilder
    private func nowNeedleOverlay(now: Date) -> some View {
        GeometryReader { geo in
            if let nowX = nowX(now: now, width: geo.size.width) {
                let h = geo.size.height
                // Dark halo + white core — full strip height (labels through track).
                Path { path in
                    path.move(to: CGPoint(x: nowX, y: 0))
                    path.addLine(to: CGPoint(x: nowX, y: h))
                }
                .stroke(Theme.nowNeedleHalo, lineWidth: 3.5)

                Path { path in
                    path.move(to: CGPoint(x: nowX, y: 0))
                    path.addLine(to: CGPoint(x: nowX, y: h))
                }
                .stroke(Theme.nowNeedle, lineWidth: 1.5)

                ZStack {
                    Circle()
                        .fill(Theme.nowNeedleHalo)
                        .frame(width: compact ? 7 : 9, height: compact ? 7 : 9)
                    Circle()
                        .fill(Theme.nowNeedle)
                        .frame(width: compact ? 3.5 : 5, height: compact ? 3.5 : 5)
                }
                .position(x: nowX, y: compact ? 2 : 3)
            }
        }
    }

    private var hourLabels: some View {
        HStack(spacing: 0) {
            ForEach(startHour...endHour, id: \.self) { hour in
                Text(label(for: hour))
                    .font(.system(size: compact ? 7 : 9))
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
        if compact {
            return "\(h)"
        }
        let suffix = hour < 12 ? "AM" : "PM"
        return "\(h) \(suffix)"
    }

    private var visibleMeetings: [Meeting] {
        meetings.filter { overlapsWorkday($0) }
    }

    private func overlapsWorkday(_ meeting: Meeting) -> Bool {
        let cal = Calendar.current
        let dayStart = cal.startOfDay(for: day)
        guard let dayEnd = cal.date(byAdding: .day, value: 1, to: dayStart),
              let workStart = cal.date(bySettingHour: startHour, minute: 0, second: 0, of: dayStart),
              let workEnd = cal.date(bySettingHour: endHour, minute: 0, second: 0, of: dayStart) else {
            return false
        }
        // Must intersect this calendar day first — EventKit can return out-of-range
        // / recurring instances, and hour-only layout used to plot them on the wrong day.
        let overlapStart = max(meeting.start, dayStart)
        let overlapEnd = min(meeting.end, dayEnd)
        guard overlapStart < overlapEnd else { return false }
        return overlapStart < workEnd && overlapEnd > workStart
    }

    private func nowX(now: Date, width: CGFloat) -> CGFloat? {
        let cal = Calendar.current
        guard cal.isDate(day, inSameDayAs: now) else { return nil }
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

/// Track with coordinate-based hover so gaps between pills clear the selection
/// (per-pill `.position` was claiming the full GeometryReader and sticking on the last meeting).
private struct TimelineTrack: View {
    let laidOut: [LaidOutMeeting]
    let day: Date
    let startHour: Int
    let endHour: Int
    let pillHeight: CGFloat
    let laneGap: CGFloat
    let trackInset: CGFloat
    let totalMinutes: CGFloat
    let showTimelineZoomIcon: Bool
    let showsRichTooltips: Bool
    @Binding var hoveredMeetingID: String?

    var body: some View {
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
                    .allowsHitTesting(false)
                }

                ForEach(laidOut) { item in
                    pillVisual(item: item, trackWidth: w)
                }
            }
            .frame(width: w, height: h, alignment: .topLeading)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                handleHover(phase, trackWidth: w)
            }
            .onTapGesture {
                guard showsRichTooltips else { return }
                guard let id = hoveredMeetingID,
                      let meeting = laidOut.first(where: { $0.meeting.id == id })?.meeting else {
                    return
                }
                openMeeting(meeting)
            }
        }
    }

    private func handleHover(_ phase: HoverPhase, trackWidth: CGFloat) {
        switch phase {
        case .active(let point):
            let hit = hitMeeting(at: point, trackWidth: trackWidth)
            hoveredMeetingID = hit?.id
            if showsRichTooltips, hit?.openURL != nil {
                NSCursor.pointingHand.set()
            } else {
                NSCursor.arrow.set()
            }
        case .ended:
            hoveredMeetingID = nil
            NSCursor.arrow.set()
        @unknown default:
            break
        }
    }

    @ViewBuilder
    private func pillVisual(item: LaidOutMeeting, trackWidth: CGFloat) -> some View {
        let frame = pillFrame(for: item, width: trackWidth)
        let highlighted = hoveredMeetingID == item.meeting.id
        let calendarColor = item.meeting.calendarTint.color
        let zoomStyled = showTimelineZoomIcon && item.meeting.isZoomMeeting
        let fill = zoomStyled ? Theme.zoomBlue : calendarColor
        let pillW = max(3, frame.width)
        let showZoomBadge = zoomStyled && pillW >= 12

        ZStack {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(highlighted ? fill.opacity(0.95) : fill.opacity(0.78))
            if showZoomBadge {
                TimelineZoomBadge()
            }
        }
        .frame(width: pillW, height: pillHeight)
        .scaleEffect(highlighted ? 1.04 : 1.0, anchor: .center)
        .offset(x: frame.minX, y: max(0, frame.minY - 2))
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.12), value: highlighted)
        .zIndex(highlighted ? 100 : Double(10 + item.lane))
    }

    private func hitMeeting(at point: CGPoint, trackWidth: CGFloat) -> Meeting? {
        let hits = laidOut.filter { hitRect(for: $0, trackWidth: trackWidth).contains(point) }
        return hits.max(by: { $0.lane < $1.lane })?.meeting
    }

    private func hitRect(for item: LaidOutMeeting, trackWidth: CGFloat) -> CGRect {
        let frame = pillFrame(for: item, width: trackWidth)
        return CGRect(
            x: frame.minX,
            y: max(0, frame.minY - 2),
            width: max(6, frame.width),
            height: frame.height + 4
        )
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
        let dayStart = cal.startOfDay(for: day)
        let mins = CGFloat(date.timeIntervalSince(dayStart) / 60)
        let start = CGFloat(startHour * 60)
        let end = CGFloat(endHour * 60)
        return min(max(mins, start), end) - start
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

/// Compact hover card for the floating strip (title, time, calendar, join hint).
struct MeetingPillTooltip: View {
    let meeting: Meeting

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(meeting.title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(2)

            Text(meeting.timeRangeLabel)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)

            HStack(spacing: 5) {
                Circle()
                    .fill(meeting.calendarTint.color)
                    .frame(width: 6, height: 6)
                Text(meeting.calendarName)
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                if meeting.isZoomMeeting {
                    Text("·")
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                    Image(systemName: "video.fill")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(Theme.zoomBlue)
                    Text("Zoom")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(Theme.zoomBlue)
                }
            }

            if meeting.openURL != nil {
                Text(meeting.isZoomMeeting ? "Click to open Zoom" : "Click to join")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.tertiary)
                    .padding(.top, 1)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: 220, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(.ultraThinMaterial)
                .shadow(color: .black.opacity(0.22), radius: 10, y: 4)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
        )
    }
}
