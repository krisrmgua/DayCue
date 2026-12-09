import AppKit
import SwiftUI
import Combine

/// Bridges popover row hover → external tooltip panel.
final class JiraHoverBridge {
    /// Full tooltip open / issue content change (key or fields).
    var onIssueChange: ((JiraIssue?) -> Void)?
    /// Row moved/resized only — reposition caret, do not rebuild the card.
    var onRowFrameChange: ((NSRect) -> Void)?
    /// Delayed clear so the cursor can move onto the tooltip to expand sections.
    var scheduleClear: ((String) -> Void)?

    /// Screen-space frame of the hovered ticket row (for caret vertical align).
    private(set) var rowScreenRect: NSRect = .zero
    private(set) var issue: JiraIssue?

    func clear() {
        issue = nil
        rowScreenRect = .zero
        onIssueChange?(nil)
    }

    /// Open / refresh the tooltip for an issue. Pass a row rect when known.
    func setIssue(_ issue: JiraIssue, rowScreenRect: NSRect = .zero) {
        let keyChanged = self.issue?.key != issue.key
        if keyChanged {
            // Drop the previous row's midY so we don't aim at the wrong ticket.
            self.rowScreenRect = .zero
        }
        if rowScreenRect.height > 1 {
            self.rowScreenRect = rowScreenRect
        }
        let contentChanged = self.issue != issue
        self.issue = issue
        if keyChanged || contentChanged {
            onIssueChange?(issue)
        }
    }

    /// Update only the row's screen frame (from the frame reader). No card rebuild.
    func setRowFrame(_ rect: NSRect) {
        guard rect.height > 1 else { return }
        let hadFrame = rowScreenRect.height > 1
        let same = hadFrame
            && abs(rect.midX - rowScreenRect.midX) < 1
            && abs(rect.midY - rowScreenRect.midY) < 1
            && abs(rect.width - rowScreenRect.width) < 1
            && abs(rect.height - rowScreenRect.height) < 1
        // Always publish after a clear (key change) even if midY matches last time —
        // otherwise the caret sticks to mouse Y on the second pass through the list.
        if same { return }
        rowScreenRect = rect
        onRowFrameChange?(rect)
    }
}

/// Reports a SwiftUI view's frame in AppKit screen coordinates (throttled).
struct ScreenFrameReader: NSViewRepresentable {
    var enabled: Bool
    var onChange: (NSRect) -> Void

    func makeNSView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.enabled = enabled
        view.onChange = onChange
        return view
    }

    func updateNSView(_ nsView: ReaderView, context: Context) {
        let wasEnabled = nsView.enabled
        nsView.enabled = enabled
        nsView.onChange = onChange
        // Do not report synchronously from updateNSView — that re-enters SwiftUI.
        if enabled {
            // Re-hovering the same row must report again (lastReported would otherwise skip).
            nsView.scheduleReport(force: !wasEnabled)
        } else if wasEnabled {
            nsView.reset()
        }
    }

    final class ReaderView: NSView {
        var enabled = false
        var onChange: ((NSRect) -> Void)?
        private var lastReported: NSRect = .zero
        private var pending: DispatchWorkItem?
        private var forceNext = false

        override func layout() {
            super.layout()
            if enabled { scheduleReport(force: false) }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if enabled { scheduleReport(force: true) }
        }

        func reset() {
            pending?.cancel()
            pending = nil
            lastReported = .zero
            forceNext = false
        }

        func scheduleReport(force: Bool) {
            if force { forceNext = true }
            pending?.cancel()
            let work = DispatchWorkItem { [weak self] in
                self?.report()
            }
            pending = work
            DispatchQueue.main.async(execute: work)
        }

        func report() {
            guard enabled, let window, bounds.width > 1, bounds.height > 1 else { return }
            let inWindow = convert(bounds, to: nil)
            let screen = window.convertToScreen(inWindow)
            let force = forceNext
            forceNext = false
            if !force,
               abs(screen.midY - lastReported.midY) < 1,
               abs(screen.midX - lastReported.midX) < 1,
               abs(screen.height - lastReported.height) < 1 {
                return
            }
            lastReported = screen
            onChange?(screen)
        }
    }
}

enum JiraTooltipPlacement: Equatable {
    /// Tooltip left of the menu — caret on the right, pointing at the row.
    case leading
    /// Tooltip right of the menu — caret on the left.
    case trailing
    /// Tooltip above the menu — caret on the bottom.
    case top
    /// Tooltip below the menu — caret on the top.
    case bottom
}

/// Shared hover-card state so expand/collapse survives issue refreshes.
final class JiraTooltipModel: ObservableObject {
    @Published var issue: JiraIssue?
    @Published var placement: JiraTooltipPlacement = .leading
    @Published var caretFraction: CGFloat = 0.5
    /// Section ids currently expanded. Empty = all collapsed.
    @Published var expanded: Set<String> = []

    func show(_ issue: JiraIssue, placement: JiraTooltipPlacement, caretFraction: CGFloat) {
        if self.issue?.key != issue.key {
            expanded = []
        }
        self.issue = issue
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
        issue = nil
        expanded = []
    }
}

/// Separate floating panel so the Jira hover card sits outside the menu popover.
final class JiraTooltipController {
    private var panel: NSPanel?
    private var hosting: NSHostingView<JiraIssueTooltip>?
    private let model = JiraTooltipModel()
    private weak var bridge: JiraHoverBridge?
    /// Visible popover content in screen coords (not the oversized window chrome).
    private var popoverContentScreenRect: () -> NSRect? = { nil }
    private var holdPopover: (() -> Void)?
    private var releasePopover: (() -> Void)?
    private var expandObserver: AnyCancellable?
    private var lastMouse = NSEvent.mouseLocation
    private var lastTargetY: CGFloat = NSEvent.mouseLocation.y
    private var clearWorkItem: DispatchWorkItem?
    private var isRelayouting = false
    /// Row midY arrived while a relayout was in flight — run again after.
    private var pendingRelayout = false

    func attach(
        bridge: JiraHoverBridge,
        popoverContentScreenRect: @escaping () -> NSRect?,
        holdPopover: (() -> Void)? = nil,
        releasePopover: (() -> Void)? = nil
    ) {
        self.bridge = bridge
        self.popoverContentScreenRect = popoverContentScreenRect
        self.holdPopover = holdPopover
        self.releasePopover = releasePopover
        bridge.onIssueChange = { [weak self] issue in
            self?.sync(issue)
        }
        bridge.onRowFrameChange = { [weak self] rect in
            self?.repositionToRow(rect)
        }
        bridge.scheduleClear = { [weak self] key in
            self?.scheduleClear(for: key)
        }
        // Only resize when expand/collapse changes — never on placement tweaks.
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

    /// Move the existing card so the caret tracks the row — no SwiftUI rebuild.
    private func repositionToRow(_ rect: NSRect) {
        guard panel != nil, model.issue != nil, rect.height > 1 else { return }
        lastTargetY = rect.midY
        // Use live lastTargetY so a later fittingSize relayout cannot snap back to mouse Y.
        relayout(targetY: lastTargetY, anchor: popoverContentScreenRect())
    }

    private var isMouseInsidePanel: Bool {
        guard let panel else { return false }
        return NSMouseInRect(NSEvent.mouseLocation, panel.frame, false)
    }

    private func scheduleClear(for key: String) {
        clearWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if self.isMouseInsidePanel, self.model.issue?.key == key {
                self.holdPopover?()
                return
            }
            if self.bridge?.issue?.key == key {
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

    var panelWindow: NSWindow? { panel }

    private func sync(_ issue: JiraIssue?) {
        guard let issue else {
            panel?.orderOut(nil)
            model.clear()
            return
        }
        lastMouse = NSEvent.mouseLocation
        let row = bridge?.rowScreenRect ?? .zero
        lastTargetY = row.height > 1 ? row.midY : lastMouse.y
        show(issue)
    }

    private func show(_ issue: JiraIssue) {
        clearWorkItem?.cancel()
        let targetY = lastTargetY
        let anchor = popoverContentScreenRect()
        let draft = layoutFrame(
            size: NSSize(width: 340, height: 120),
            anchor: anchor,
            targetY: targetY
        )
        model.show(issue, placement: draft.placement, caretFraction: draft.caretFraction)

        if hosting == nil {
            let host = NSHostingView(rootView: JiraIssueTooltip(model: model))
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
            // Clicks needed so disclosure rows can expand/collapse.
            p.ignoresMouseEvents = false
            p.becomesKeyOnlyIfNeeded = true
            p.contentView = host
            panel = p
        }
        // Keep the same hosting root — model publishes drive SwiftUI updates.
        // Recreating rootView on every hover was part of the lockup.

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            // Always re-read lastTargetY — row frame may have arrived since show().
            self.relayout(targetY: self.lastTargetY, anchor: self.popoverContentScreenRect())
            self.panel?.orderFrontRegardless()
        }
    }

    private func relayoutKeepingAnchor() {
        guard panel != nil, model.issue != nil else { return }
        relayout(targetY: lastTargetY, anchor: popoverContentScreenRect())
    }

    private func relayout(targetY: CGFloat, anchor: NSRect?) {
        guard panel != nil, hosting != nil else { return }
        // Always keep the latest aim, even if we have to defer the actual layout pass.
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
            size = NSSize(width: 340, height: 120)
        }
        size.width = min(max(size.width, 220), 360)
        size.height = min(max(size.height, 80), 420)

        // Prefer the latest row midY if the bridge has it (beats a stale capture).
        let aimY: CGFloat = {
            let row = bridge?.rowScreenRect ?? .zero
            return row.height > 1 ? row.midY : lastTargetY
        }()
        lastTargetY = aimY

        let final = layoutFrame(size: size, anchor: anchor ?? popoverContentScreenRect(), targetY: aimY)
        if model.placement != final.placement {
            model.placement = final.placement
        }
        if abs(model.caretFraction - final.caretFraction) > 0.01 {
            model.caretFraction = final.caretFraction
        }

        panel.setContentSize(size)
        panel.setFrameOrigin(final.origin)
    }

    private struct Layout {
        var origin: NSPoint
        var placement: JiraTooltipPlacement
        var caretFraction: CGFloat
    }

    /// Prefer left of the popover; flip to right / above / below if that clips the screen.
    /// `targetY` is the screen Y the caret tip should hit (ticket row midY).
    private func layoutFrame(size: NSSize, anchor: NSRect?, targetY: CGFloat) -> Layout {
        // Tip just kisses the menu edge — deep overlap made the caret vanish into the list bg.
        let overlap: CGFloat = 3
        let mouse = lastMouse
        let screen = (anchor.flatMap { anchorScreen(for: $0) })
            ?? NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })
            ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1400, height: 900)

        // Aim the caret tip at the ticket row midY. Prefer centering the bubble on
        // that Y; if screen edges clamp it, slide the caret so the tip still hits.
        var placement: JiraTooltipPlacement = .leading
        var x: CGFloat
        var y = targetY - size.height / 2

        if let anchor {
            let leftX = anchor.minX - size.width + overlap
            let rightX = anchor.maxX - overlap
            if leftX >= visible.minX + 4 {
                placement = .leading
                x = leftX
            } else if rightX + size.width <= visible.maxX - 4 {
                placement = .trailing
                x = rightX
            } else {
                x = min(max(anchor.midX - size.width / 2, visible.minX + 4),
                        visible.maxX - size.width - 4)
                let above = anchor.maxY - overlap
                let below = anchor.minY - size.height + overlap
                if above + size.height <= visible.maxY {
                    placement = .top
                    y = above
                } else {
                    placement = .bottom
                    y = max(below, visible.minY + 4)
                }
            }
        } else {
            x = mouse.x - size.width + overlap
            if x < visible.minX + 4 {
                placement = .trailing
                x = mouse.x - overlap
            } else {
                placement = .leading
            }
        }

        x = min(max(x, visible.minX + 4), visible.maxX - size.width - 4)
        y = min(max(y, visible.minY + 4), visible.maxY - size.height - 4)

        let adjustedCaret: CGFloat
        switch placement {
        case .leading, .trailing:
            // SwiftUI Shape Y grows downward: frac 0 = top. AppKit tip Y =
            // origin.y + height * (1 - frac). Solve for frac so tip == targetY.
            let fromTop = 1 - ((targetY - y) / max(size.height, 1))
            adjustedCaret = min(max(fromTop, 0.12), 0.88)
            // Re-anchor Y so the (possibly clamped) caret tip still lands on targetY.
            let tipFromBottom = size.height * (1 - adjustedCaret)
            let aimedY = targetY - tipFromBottom
            y = min(max(aimedY, visible.minY + 4), visible.maxY - size.height - 4)
        case .top, .bottom:
            let fromLeading = ((anchor?.midX ?? mouse.x) - x) / max(size.width, 1)
            adjustedCaret = min(max(fromLeading, 0.12), 0.88)
        }

        return Layout(
            origin: NSPoint(x: x, y: y),
            placement: placement,
            caretFraction: adjustedCaret
        )
    }

    private func anchorScreen(for frame: NSRect) -> NSScreen? {
        NSScreen.screens.first { NSIntersectsRect($0.frame, frame) } ?? NSScreen.main
    }
}

/// Hover card for sprint tickets — speech bubble points at the hovered row.
struct JiraIssueTooltip: View {
    @ObservedObject var model: JiraTooltipModel

    private var issue: JiraIssue? { model.issue }

    private var statusColor: Color {
        guard let issue else { return Theme.muted }
        return Theme.jiraStatusColor(status: issue.status, category: issue.statusCategory)
    }

    private var tooltipComments: [JiraCommentPreview] {
        guard let issue else { return [] }
        let nearUpdate = issue.recentComments.filter {
            abs($0.created.timeIntervalSince(issue.updated)) < 180
        }
        let source = nearUpdate.isEmpty ? issue.recentComments : nearUpdate
        return Array(source.suffix(3).reversed())
    }

    var body: some View {
        Group {
            if let issue {
                content(issue)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .frame(width: 320, alignment: .leading)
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
    private func content(_ issue: JiraIssue) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(issue.key)
                    .font(.system(size: 11, weight: .semibold).monospaced())
                    .foregroundStyle(Theme.jiraTicketKey)

                Text(issue.status)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(statusColor)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(
                        Capsule(style: .continuous)
                            .fill(statusColor.opacity(0.16))
                    )

                Spacer(minLength: 0)
            }

            HStack(spacing: 6) {
                if !issue.issueType.isEmpty {
                    Text(issue.issueType)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                if let points = issue.storyPoints {
                    if !issue.issueType.isEmpty {
                        Text("·")
                            .font(.system(size: 9))
                            .foregroundStyle(.tertiary)
                    }
                    Text("\(formatPoints(points)) pts")
                        .font(.system(size: 9, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Theme.brandAmber)
                }
                Spacer(minLength: 0)
            }

            Divider().opacity(0.3)

            Text(issue.summary)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            if !issue.descriptionText.isEmpty {
                collapsible(
                    id: "description",
                    title: "Description",
                    preview: firstLinePreview(issue.descriptionText)
                ) {
                    FormattedJiraText(text: issue.descriptionText)
                }
            }

            if let due = issue.dueDate, !due.isEmpty {
                collapsible(
                    id: "due",
                    title: "Due date",
                    preview: formatDue(due)
                ) {
                    Text(formatDue(due))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.primary)
                }
            }

            if !tooltipComments.isEmpty {
                collapsible(
                    id: "comments",
                    title: "Comments",
                    preview: "\(tooltipComments.count) shown"
                ) {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(tooltipComments) { comment in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(comment.author)
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                FormattedJiraText(text: comment.body)
                            }
                        }
                    }
                }
            }

            Text("Click rows to expand · Open / right-click status in menu")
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

    private func firstLinePreview(_ text: String) -> String {
        let line = text
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty }
            .map { String($0) } ?? text
        // Strip light markdown markers from the collapsed preview.
        return line
            .replacingOccurrences(of: #"^#{1,3}\s+"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"^[-*]\s+"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\*\*(.+?)\*\*"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"_(.+?)_"#, with: "$1", options: .regularExpression)
    }

    private func formatPoints(_ value: Double) -> String {
        if value.rounded() == value {
            return String(Int(value))
        }
        return String(format: "%g", value)
    }

    private func formatDue(_ raw: String) -> String {
        let inFmt = DateFormatter()
        inFmt.locale = Locale(identifier: "en_US_POSIX")
        inFmt.dateFormat = "yyyy-MM-dd"
        let outFmt = DateFormatter()
        outFmt.dateStyle = .medium
        outFmt.timeStyle = .none
        if let date = inFmt.date(from: raw) {
            return outFmt.string(from: date)
        }
        return raw
    }
}

/// Renders Jira ADF-flattened markdown-ish text with paragraphs, headings, and lists.
private struct FormattedJiraText: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .heading(let value):
                    inlineText(value)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                case .bullet(let value):
                    HStack(alignment: .top, spacing: 5) {
                        Text("•")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 8, alignment: .center)
                        inlineText(value)
                            .font(.system(size: 10))
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                case .numbered(let index, let value):
                    HStack(alignment: .top, spacing: 5) {
                        Text("\(index).")
                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 14, alignment: .trailing)
                        inlineText(value)
                            .font(.system(size: 10))
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                case .quote(let value):
                    inlineText(value)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .padding(.leading, 6)
                        .overlay(alignment: .leading) {
                            Rectangle()
                                .fill(Color.secondary.opacity(0.35))
                                .frame(width: 2)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                case .code(let value):
                    Text(value)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.primary)
                        .padding(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(Color.primary.opacity(0.06))
                        )
                case .rule:
                    Divider().opacity(0.35)
                case .paragraph(let value):
                    inlineText(value)
                        .font(.system(size: 10))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private enum Block {
        case heading(String)
        case bullet(String)
        case numbered(Int, String)
        case quote(String)
        case code(String)
        case rule
        case paragraph(String)
    }

    private var blocks: [Block] {
        var result: [Block] = []
        var paragraphLines: [String] = []
        var inCode = false
        var codeLines: [String] = []

        func flushParagraph() {
            let joined = paragraphLines
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .joined(separator: "\n")
            paragraphLines.removeAll()
            guard !joined.isEmpty else { return }
            result.append(.paragraph(joined))
        }

        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine)
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.hasPrefix("```") {
                if inCode {
                    result.append(.code(codeLines.joined(separator: "\n")))
                    codeLines.removeAll()
                    inCode = false
                } else {
                    flushParagraph()
                    inCode = true
                }
                continue
            }
            if inCode {
                codeLines.append(line)
                continue
            }

            if trimmed.isEmpty {
                flushParagraph()
                continue
            }
            if trimmed == "---" {
                flushParagraph()
                result.append(.rule)
                continue
            }
            if let heading = trimmed.range(of: #"^#{1,3}\s+"#, options: .regularExpression) {
                flushParagraph()
                result.append(.heading(String(trimmed[heading.upperBound...])))
                continue
            }
            if let bullet = trimmed.range(of: #"^[-*]\s+"#, options: .regularExpression) {
                flushParagraph()
                result.append(.bullet(String(trimmed[bullet.upperBound...])))
                continue
            }
            if let match = trimmed.range(of: #"^(\d+)\.\s+"#, options: .regularExpression) {
                flushParagraph()
                let numberText = trimmed[match]
                let number = Int(numberText.filter(\.isNumber)) ?? 1
                result.append(.numbered(number, String(trimmed[match.upperBound...])))
                continue
            }
            if trimmed.hasPrefix("> ") {
                flushParagraph()
                result.append(.quote(String(trimmed.dropFirst(2))))
                continue
            }
            paragraphLines.append(line)
        }

        if inCode {
            result.append(.code(codeLines.joined(separator: "\n")))
        }
        flushParagraph()
        return result
    }

    private func inlineText(_ value: String) -> Text {
        if let attributed = try? AttributedString(
            markdown: value,
            options: AttributedString.MarkdownParsingOptions(
                interpretedSyntax: .inlineOnlyPreservingWhitespace
            )
        ) {
            return Text(attributed)
        }
        return Text(value)
    }
}

// MARK: - Speech bubble

private enum BubbleMetrics {
    static let corner: CGFloat = 8
    static let caretDepth: CGFloat = 11
    static let caretHalf: CGFloat = 8
}

private struct SpeechBubbleBackground: View {
    let placement: JiraTooltipPlacement
    let caretFraction: CGFloat

    private var fill: some ShapeStyle {
        Color(nsColor: .windowBackgroundColor).opacity(0.94)
    }

    var body: some View {
        let body = BubbleBodyShape(placement: placement)
        let caret = BubbleCaretShape(placement: placement, caretFraction: caretFraction, closed: true)
        let caretEdges = BubbleCaretShape(placement: placement, caretFraction: caretFraction, closed: false)
        ZStack {
            body
                .fill(.regularMaterial)
            body
                .fill(fill)
            caret
                .fill(fill)
            // Only the two sides that meet at the tip — not the base against the body.
            caretEdges
                .stroke(Color.primary.opacity(0.55), lineWidth: 1.2)
            caretEdges
                .stroke(Color.white.opacity(0.22), lineWidth: 0.6)
            body
                .strokeBorder(Color.primary.opacity(0.18), lineWidth: 1)
                .shadow(color: .black.opacity(0.22), radius: 10, y: 4)
        }
    }
}

private struct BubbleBodyShape: InsettableShape {
    var placement: JiraTooltipPlacement
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> BubbleBodyShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard r.width > 4, r.height > 4 else { return Path() }
        var body = r
        switch placement {
        case .leading:
            body.size.width -= BubbleMetrics.caretDepth
        case .trailing:
            body.origin.x += BubbleMetrics.caretDepth
            body.size.width -= BubbleMetrics.caretDepth
        case .top:
            body.size.height -= BubbleMetrics.caretDepth
        case .bottom:
            body.origin.y += BubbleMetrics.caretDepth
            body.size.height -= BubbleMetrics.caretDepth
        }
        let radius = min(BubbleMetrics.corner, min(body.width, body.height) / 2)
        return Path(roundedRect: body, cornerRadius: radius)
    }
}

private struct BubbleCaretShape: Shape {
    var placement: JiraTooltipPlacement
    var caretFraction: CGFloat
    /// When false, only the two edges that meet at the tip (no base across the body).
    var closed: Bool = true

    func path(in rect: CGRect) -> Path {
        guard rect.width > 4, rect.height > 4 else { return Path() }

        var body = rect
        switch placement {
        case .leading:
            body.size.width -= BubbleMetrics.caretDepth
        case .trailing:
            body.origin.x += BubbleMetrics.caretDepth
            body.size.width -= BubbleMetrics.caretDepth
        case .top:
            body.size.height -= BubbleMetrics.caretDepth
        case .bottom:
            body.origin.y += BubbleMetrics.caretDepth
            body.size.height -= BubbleMetrics.caretDepth
        }

        let half = BubbleMetrics.caretHalf
        let frac = min(max(caretFraction, 0.12), 0.88)
        let tip: CGPoint
        let a: CGPoint
        let b: CGPoint

        switch placement {
        case .leading:
            // frac is from the top (SwiftUI).
            let cy = body.minY + body.height * frac
            tip = CGPoint(x: rect.maxX, y: cy)
            a = CGPoint(x: body.maxX - 0.5, y: cy - half)
            b = CGPoint(x: body.maxX - 0.5, y: cy + half)
        case .trailing:
            let cy = body.minY + body.height * frac
            tip = CGPoint(x: rect.minX, y: cy)
            a = CGPoint(x: body.minX + 0.5, y: cy - half)
            b = CGPoint(x: body.minX + 0.5, y: cy + half)
        case .top:
            let cx = body.minX + body.width * frac
            tip = CGPoint(x: cx, y: rect.maxY)
            a = CGPoint(x: cx - half, y: body.maxY - 0.5)
            b = CGPoint(x: cx + half, y: body.maxY - 0.5)
        case .bottom:
            let cx = body.minX + body.width * frac
            tip = CGPoint(x: cx, y: rect.minY)
            a = CGPoint(x: cx - half, y: body.minY + 0.5)
            b = CGPoint(x: cx + half, y: body.minY + 0.5)
        }

        var path = Path()
        path.move(to: a)
        path.addLine(to: tip)
        path.addLine(to: b)
        if closed {
            path.closeSubpath()
        }
        return path
    }
}
