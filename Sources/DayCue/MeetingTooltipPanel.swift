import AppKit
import SwiftUI
import Combine

/// Bridges popover meeting-row hover → external tooltip panel.
final class MeetingHoverBridge {
    var onMeetingChange: ((Meeting?) -> Void)?
    var onRowFrameChange: ((NSRect) -> Void)?
    var scheduleClear: ((String) -> Void)?

    private(set) var rowScreenRect: NSRect = .zero
    private(set) var meeting: Meeting?

    func clear() {
        meeting = nil
        rowScreenRect = .zero
        onMeetingChange?(nil)
    }

    func setMeeting(_ meeting: Meeting, rowScreenRect: NSRect = .zero) {
        let idChanged = self.meeting?.id != meeting.id
        if idChanged {
            self.rowScreenRect = .zero
        }
        if rowScreenRect.height > 1 {
            self.rowScreenRect = rowScreenRect
        }
        let contentChanged = self.meeting != meeting
        self.meeting = meeting
        if idChanged || contentChanged {
            onMeetingChange?(meeting)
        }
    }

    func setRowFrame(_ rect: NSRect) {
        guard rect.height > 1 else { return }
        let hadFrame = rowScreenRect.height > 1
        let same = hadFrame
            && abs(rect.midX - rowScreenRect.midX) < 1
            && abs(rect.midY - rowScreenRect.midY) < 1
            && abs(rect.width - rowScreenRect.width) < 1
            && abs(rect.height - rowScreenRect.height) < 1
        if same { return }
        rowScreenRect = rect
        onRowFrameChange?(rect)
    }
}

final class MeetingTooltipModel: ObservableObject {
    @Published var meeting: Meeting?
    @Published var placement: TooltipPlacement = .leading
    @Published var caretFraction: CGFloat = 0.5
    @Published var expanded: Set<String> = []

    func show(_ meeting: Meeting, placement: TooltipPlacement, caretFraction: CGFloat) {
        if self.meeting?.id != meeting.id {
            expanded = []
        }
        self.meeting = meeting
        self.placement = placement
        self.caretFraction = caretFraction
    }

    func toggle(_ section: String) {
        if expanded.contains(section) {
            expanded.remove(section)
        } else {
            expanded.insert(section)
        }
    }

    func clear() {
        meeting = nil
        expanded = []
    }
}

/// Floating speech-bubble hover card for meetings in the menu list.
final class MeetingTooltipController {
    private var panel: NSPanel?
    private var hosting: NSHostingView<MeetingHoverTooltip>?
    private let model = MeetingTooltipModel()
    private weak var bridge: MeetingHoverBridge?
    private var popoverContentScreenRect: () -> NSRect? = { nil }
    private var holdPopover: (() -> Void)?
    private var releasePopover: (() -> Void)?
    private var expandObserver: AnyCancellable?
    private var lastMouse = NSEvent.mouseLocation
    private var lastTargetY: CGFloat = NSEvent.mouseLocation.y
    private var clearWorkItem: DispatchWorkItem?
    private var isRelayouting = false
    private var pendingRelayout = false

    func attach(
        bridge: MeetingHoverBridge,
        popoverContentScreenRect: @escaping () -> NSRect?,
        holdPopover: (() -> Void)? = nil,
        releasePopover: (() -> Void)? = nil
    ) {
        self.bridge = bridge
        self.popoverContentScreenRect = popoverContentScreenRect
        self.holdPopover = holdPopover
        self.releasePopover = releasePopover
        bridge.onMeetingChange = { [weak self] meeting in
            self?.sync(meeting)
        }
        bridge.onRowFrameChange = { [weak self] rect in
            self?.repositionToRow(rect)
        }
        bridge.scheduleClear = { [weak self] id in
            self?.scheduleClear(for: id)
        }
        expandObserver = model.$expanded
            .removeDuplicates()
            .dropFirst()
            .debounce(for: .milliseconds(30), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.holdPopover?()
                self.relayoutKeepingAnchor()
            }
    }

    private func repositionToRow(_ rect: NSRect) {
        guard panel != nil, model.meeting != nil, rect.height > 1 else { return }
        lastTargetY = rect.midY
        relayout(targetY: lastTargetY, anchor: popoverContentScreenRect())
    }

    private var isMouseInsidePanel: Bool {
        guard let panel else { return false }
        return NSMouseInRect(NSEvent.mouseLocation, panel.frame, false)
    }

    private func scheduleClear(for id: String) {
        clearWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if self.isMouseInsidePanel, self.model.meeting?.id == id {
                self.holdPopover?()
                return
            }
            if self.bridge?.meeting?.id == id {
                self.bridge?.clear()
            }
        }
        clearWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: work)
    }

    func hide() {
        panel?.orderOut(nil)
        panel = nil
        hosting = nil
        model.clear()
        bridge?.clear()
        releasePopover?()
    }

    func expandSectionsForDocs(_ sections: [String]) {
        for section in sections {
            model.expanded.insert(section)
        }
        relayoutKeepingAnchor()
    }

    var panelWindow: NSWindow? { panel }

    private func sync(_ meeting: Meeting?) {
        guard let meeting else {
            panel?.orderOut(nil)
            model.clear()
            return
        }
        lastMouse = NSEvent.mouseLocation
        let row = bridge?.rowScreenRect ?? .zero
        lastTargetY = row.height > 1 ? row.midY : lastMouse.y
        show(meeting)
    }

    private func show(_ meeting: Meeting) {
        clearWorkItem?.cancel()
        let targetY = lastTargetY
        let anchor = popoverContentScreenRect()
        let draft = TooltipLayout.frame(
            size: NSSize(width: 320, height: 110),
            anchor: anchor,
            targetY: targetY,
            mouse: lastMouse
        )
        model.show(meeting, placement: draft.placement, caretFraction: draft.caretFraction)

        if hosting == nil {
            let host = NSHostingView(rootView: MeetingHoverTooltip(model: model))
            hosting = host

            let p = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 280, height: 100),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.level = .popUpMenu
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.hidesOnDeactivate = false
            p.ignoresMouseEvents = false
            p.becomesKeyOnlyIfNeeded = true
            p.contentView = host
            panel = p
        }

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.relayout(targetY: self.lastTargetY, anchor: self.popoverContentScreenRect())
            self.panel?.orderFrontRegardless()
        }
    }

    private func relayoutKeepingAnchor() {
        guard panel != nil, model.meeting != nil else { return }
        relayout(targetY: lastTargetY, anchor: popoverContentScreenRect())
    }

    private func relayout(targetY: CGFloat, anchor: NSRect?) {
        guard panel != nil, hosting != nil else { return }
        lastTargetY = targetY
        if isRelayouting {
            pendingRelayout = true
            return
        }
        isRelayouting = true
        defer {
            isRelayouting = false
            if pendingRelayout {
                pendingRelayout = false
                relayout(targetY: lastTargetY, anchor: popoverContentScreenRect())
            }
        }

        guard let panel, let hosting else { return }
        hosting.layoutSubtreeIfNeeded()

        var size = hosting.fittingSize
        if size.width < 10 || size.height < 10 {
            size = NSSize(width: 320, height: 110)
        }
        size.width = min(max(size.width, 220), 360)
        size.height = min(max(size.height, 70), 420)

        let aimY: CGFloat = {
            let row = bridge?.rowScreenRect ?? .zero
            return row.height > 1 ? row.midY : lastTargetY
        }()
        lastTargetY = aimY

        let final = TooltipLayout.frame(
            size: size,
            anchor: anchor ?? popoverContentScreenRect(),
            targetY: aimY,
            mouse: lastMouse
        )
        if model.placement != final.placement {
            model.placement = final.placement
        }
        if abs(model.caretFraction - final.caretFraction) > 0.01 {
            model.caretFraction = final.caretFraction
        }

        panel.setContentSize(size)
        panel.setFrameOrigin(final.origin)
    }
}

struct MeetingHoverTooltip: View {
    @ObservedObject var model: MeetingTooltipModel

    private var meeting: Meeting? { model.meeting }

    var body: some View {
        Group {
            if let meeting {
                content(meeting)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .frame(width: 300, alignment: .leading)
                    .padding(edgeInsetsForCaret)
                    .background {
                        SpeechBubbleBackground(
                            placement: model.placement,
                            caretFraction: model.caretFraction
                        )
                    }
            }
        }
    }

    private var edgeInsetsForCaret: EdgeInsets {
        let d = BubbleMetrics.caretDepth
        switch model.placement {
        case .leading: return EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: d)
        case .trailing: return EdgeInsets(top: 0, leading: d, bottom: 0, trailing: 0)
        case .top: return EdgeInsets(top: 0, leading: 0, bottom: d, trailing: 0)
        case .bottom: return EdgeInsets(top: d, leading: 0, bottom: 0, trailing: 0)
        }
    }

    @ViewBuilder
    private func content(_ meeting: Meeting) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(meeting.title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            Text(meeting.timeRangeLabel)
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)

            HStack(spacing: 5) {
                Circle()
                    .fill(meeting.calendarTint.color)
                    .frame(width: 7, height: 7)
                Text(meeting.calendarName)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                if meeting.isZoomMeeting {
                    Text("·")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                    Image(systemName: "video.fill")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Theme.zoomBlue)
                    Text("Zoom")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Theme.zoomBlue)
                } else if meeting.openURL != nil {
                    Text("·")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                    Text("Join link")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Theme.accent)
                }

                Spacer(minLength: 0)
            }

            if let location = meeting.location, !location.isEmpty {
                Divider().opacity(0.3)
                collapsible(id: "location", title: "Location", preview: location) {
                    Text(location)
                        .font(.system(size: 10))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            if let notes = meeting.notes, !notes.isEmpty {
                if meeting.location == nil || meeting.location?.isEmpty == true {
                    Divider().opacity(0.3)
                }
                collapsible(id: "notes", title: "Notes", preview: notes) {
                    Text(notes)
                        .font(.system(size: 10))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            Text(meeting.openURL == nil
                 ? "No join link · open in Calendar for details"
                 : (meeting.isZoomMeeting ? "Click row to open Zoom" : "Click row to join"))
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.tertiary)
                .padding(.top, 2)
        }
    }

    private func collapsible<Content: View>(
        id: String,
        title: String,
        preview: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let isOpen = model.expanded.contains(id)
        return VStack(alignment: .leading, spacing: 4) {
            Button {
                model.toggle(id)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: isOpen ? "chevron.down" : "chevron.right")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 8)
                    Text(title)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                    if !isOpen {
                        Text(preview)
                            .font(.system(size: 10))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isOpen {
                content()
                    .padding(.leading, 14)
                    .padding(.bottom, 2)
            }
        }
    }
}
