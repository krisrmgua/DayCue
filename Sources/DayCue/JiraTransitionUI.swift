import AppKit
import SwiftUI

/// Right-click actions for sprint tickets (status + comment).
enum JiraTransitionUI {
    @MainActor
    static func presentMenu(
        for issue: JiraIssue,
        store: JiraStore,
        holdPopover: (() -> Void)?,
        releasePopover: (() -> Void)?
    ) {
        holdPopover?()
        let mouse = NSEvent.mouseLocation

        Task { @MainActor in
            // Open + Add comment always; status list is best-effort.
            let transitions = (try? await store.transitions(for: issue.key)) ?? []

            let menu = NSMenu()
            menu.autoenablesItems = false

            let openItem = NSMenuItem(
                title: "Open \(issue.key) in Jira",
                action: #selector(MenuTarget.openURL(_:)),
                keyEquivalent: ""
            )
            openItem.target = MenuTarget.shared
            openItem.representedObject = issue.browseURL
            menu.addItem(openItem)

            let commentItem = NSMenuItem(
                title: "Add comment…",
                action: #selector(MenuTarget.pickComment(_:)),
                keyEquivalent: ""
            )
            commentItem.target = MenuTarget.shared
            commentItem.representedObject = CommentPick(
                issue: issue,
                store: store,
                releasePopover: releasePopover
            )
            menu.addItem(commentItem)
            menu.addItem(.separator())

            if transitions.isEmpty {
                let none = NSMenuItem(title: "No status transitions", action: nil, keyEquivalent: "")
                none.isEnabled = false
                menu.addItem(none)
            } else {
                let header = NSMenuItem(title: "Set status", action: nil, keyEquivalent: "")
                header.isEnabled = false
                menu.addItem(header)

                for transition in transitions {
                    let title: String
                    if transition.toStatus.caseInsensitiveCompare(transition.name) == .orderedSame {
                        title = transition.name
                    } else {
                        title = "\(transition.name) → \(transition.toStatus)"
                    }
                    let item = NSMenuItem(
                        title: title,
                        action: #selector(MenuTarget.pickTransition(_:)),
                        keyEquivalent: ""
                    )
                    item.target = MenuTarget.shared
                    item.representedObject = TransitionPick(
                        issue: issue,
                        transition: transition,
                        store: store,
                        releasePopover: releasePopover
                    )
                    realAdd(menu, item)
                }
            }

            menu.popUp(positioning: nil, at: mouse, in: nil)
            // If the user dismisses without choosing, release shortly after.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                releasePopover?()
            }
        }
    }

    @MainActor
    static func presentCommentForm(
        for issue: JiraIssue,
        store: JiraStore,
        releasePopover: (() -> Void)?
    ) {
        releasePopover?()
        let panel = CommentFormPanel(issue: issue) { body in
            Task {
                do {
                    try await store.addComment(issueKey: issue.key, body: body)
                } catch {
                    await MainActor.run {
                        presentAlert(
                            title: issue.key,
                            message: error.localizedDescription,
                            openURL: issue.browseURL
                        )
                    }
                }
            }
        }
        panel.show()
    }

    private static func realAdd(_ menu: NSMenu, _ item: NSMenuItem) {
        menu.addItem(item)
    }

    @MainActor
    static func runTransition(
        issue: JiraIssue,
        transition: JiraTransitionOption,
        store: JiraStore,
        releasePopover: (() -> Void)?
    ) {
        releasePopover?()

        // TECH workflow validator: Parent required before leaving backlog for active work.
        // Jira does not mark parent required on the transition fields expand, so catch it here.
        if issue.parentKey == nil && transitionNeedsParent(transition) {
            presentAlert(
                title: issue.key,
                message: "Jira needs a Parent issue before \(transition.toStatus). Open the ticket, set Parent, then retry.",
                openURL: issue.browseURL
            )
            return
        }

        if !transition.requiresComment && !transition.requiresResolution {
            Task {
                do {
                    try await store.applyTransition(
                        issueKey: issue.key,
                        transition: transition,
                        comment: nil,
                        resolutionId: nil
                    )
                } catch {
                    await MainActor.run {
                        presentAlert(
                            title: issue.key,
                            message: error.localizedDescription,
                            openURL: issue.browseURL
                        )
                    }
                }
            }
            return
        }

        let panel = TransitionFormPanel(
            issue: issue,
            transition: transition
        ) { comment, resolutionId in
            Task {
                do {
                    try await store.applyTransition(
                        issueKey: issue.key,
                        transition: transition,
                        comment: comment,
                        resolutionId: resolutionId
                    )
                } catch {
                    await MainActor.run {
                        presentAlert(
                            title: issue.key,
                            message: error.localizedDescription,
                            openURL: issue.browseURL
                        )
                    }
                }
            }
        }
        panel.show()
    }

    private static func transitionNeedsParent(_ transition: JiraTransitionOption) -> Bool {
        let to = transition.toStatus.lowercased()
        let name = transition.name.lowercased()
        if transition.toCategory == "indeterminate" { return true }
        if to.contains("progress") || name.contains("progress") { return true }
        if to.contains("review") || name.contains("review") { return true }
        if to.contains("blocked") || name.contains("blocked") { return true }
        return false
    }

    @MainActor
    private static func presentAlert(title: String, message: String, openURL: URL? = nil) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        if openURL != nil {
            alert.addButton(withTitle: "Open in Jira")
            alert.addButton(withTitle: "OK")
        } else {
            alert.addButton(withTitle: "OK")
        }
        let result = alert.runModal()
        if openURL != nil, result == .alertFirstButtonReturn, let openURL {
            NSWorkspace.shared.open(openURL)
        }
    }
}

private struct TransitionPick {
    let issue: JiraIssue
    let transition: JiraTransitionOption
    let store: JiraStore
    let releasePopover: (() -> Void)?
}

private struct CommentPick {
    let issue: JiraIssue
    let store: JiraStore
    let releasePopover: (() -> Void)?
}

@MainActor
private final class MenuTarget: NSObject {
    static let shared = MenuTarget()

    @objc func openURL(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        NSWorkspace.shared.open(url)
    }

    @objc func pickTransition(_ sender: NSMenuItem) {
        guard let pick = sender.representedObject as? TransitionPick else { return }
        JiraTransitionUI.runTransition(
            issue: pick.issue,
            transition: pick.transition,
            store: pick.store,
            releasePopover: pick.releasePopover
        )
    }

    @objc func pickComment(_ sender: NSMenuItem) {
        guard let pick = sender.representedObject as? CommentPick else { return }
        JiraTransitionUI.presentCommentForm(
            for: pick.issue,
            store: pick.store,
            releasePopover: pick.releasePopover
        )
    }
}

// MARK: - Comment / resolution form

private final class TransitionFormPanel {
    /// Keep the panel alive while the window is open (`weak self` in buttons otherwise no-ops).
    private static var retained: TransitionFormPanel?

    private var window: NSWindow?
    private let issue: JiraIssue
    private let transition: JiraTransitionOption
    private let onSubmit: (String?, String?) -> Void

    init(issue: JiraIssue, transition: JiraTransitionOption, onSubmit: @escaping (String?, String?) -> Void) {
        self.issue = issue
        self.transition = transition
        self.onSubmit = onSubmit
    }

    @MainActor
    func show() {
        Self.retained = self
        let root = TransitionFormView(
            issueKey: issue.key,
            summary: issue.summary,
            transitionName: transition.name,
            toStatus: transition.toStatus,
            requiresComment: transition.requiresComment,
            requiresResolution: transition.requiresResolution,
            resolutions: transition.resolutions,
            onCancel: { [weak self] in
                self?.dismiss()
            },
            onSubmit: { [weak self] comment, resolutionId in
                guard let self else { return }
                let submit = self.onSubmit
                self.dismiss()
                submit(comment, resolutionId)
            }
        )
        let hosting = NSHostingController(rootView: root)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 300),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "\(issue.key) → \(transition.toStatus)"
        window.contentViewController = hosting
        window.isReleasedWhenClosed = false
        window.center()
        window.level = .floating
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = window
    }

    @MainActor
    private func dismiss() {
        window?.close()
        window = nil
        if Self.retained === self {
            Self.retained = nil
        }
    }
}

private struct TransitionFormView: View {
    let issueKey: String
    let summary: String
    let transitionName: String
    let toStatus: String
    let requiresComment: Bool
    let requiresResolution: Bool
    let resolutions: [JiraResolutionOption]
    let onCancel: () -> Void
    let onSubmit: (String?, String?) -> Void

    @State private var comment = ""
    @State private var resolutionId: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(summary)
                .font(.system(size: 12, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)

            Text("\(transitionName) → \(toStatus)")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            if requiresResolution {
                Picker("Resolution", selection: $resolutionId) {
                    Text("Select…").tag("")
                    ForEach(resolutions) { res in
                        Text(res.name).tag(res.id)
                    }
                }
                .onAppear {
                    if resolutionId.isEmpty {
                        resolutionId = preferredResolutionId() ?? ""
                    }
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(requiresComment ? "Comment (required)" : "Comment (optional)")
                    .font(.system(size: 11, weight: .medium))
                TextEditor(text: $comment)
                    .font(.system(size: 12))
                    .frame(minHeight: 90)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                    )
            }

            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Update") {
                    onSubmit(
                        comment.trimmingCharacters(in: .whitespacesAndNewlines),
                        requiresResolution ? resolutionId : nil
                    )
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!canSubmit)
            }
        }
        .padding(16)
        .frame(width: 420)
    }

    private var canSubmit: Bool {
        if requiresComment && comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return false
        }
        if requiresResolution && resolutionId.isEmpty {
            return false
        }
        return true
    }

    private func preferredResolutionId() -> String? {
        let preferred = ["Done", "Fixed", "Completed"]
        for name in preferred {
            if let match = resolutions.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
                return match.id
            }
        }
        return resolutions.first?.id
    }
}

// MARK: - Standalone comment form

private final class CommentFormPanel {
    /// Keep the panel alive while the window is open (`weak self` in buttons otherwise no-ops).
    private static var retained: CommentFormPanel?

    private var window: NSWindow?
    private let issue: JiraIssue
    private let onSubmit: (String) -> Void

    init(issue: JiraIssue, onSubmit: @escaping (String) -> Void) {
        self.issue = issue
        self.onSubmit = onSubmit
    }

    @MainActor
    func show() {
        Self.retained = self
        let root = CommentFormView(
            issueKey: issue.key,
            summary: issue.summary,
            onCancel: { [weak self] in
                self?.dismiss()
            },
            onSubmit: { [weak self] body in
                guard let self else { return }
                let submit = self.onSubmit
                self.dismiss()
                submit(body)
            }
        )
        let hosting = NSHostingController(rootView: root)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 240),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "\(issue.key) · comment"
        window.contentViewController = hosting
        window.isReleasedWhenClosed = false
        window.center()
        window.level = .floating
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = window
    }

    @MainActor
    private func dismiss() {
        window?.close()
        window = nil
        if Self.retained === self {
            Self.retained = nil
        }
    }
}

private struct CommentFormView: View {
    let issueKey: String
    let summary: String
    let onCancel: () -> Void
    let onSubmit: (String) -> Void

    @State private var comment = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(summary)
                .font(.system(size: 12, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)

            Text("Comment on \(issueKey)")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            TextEditor(text: $comment)
                .font(.system(size: 12))
                .frame(minHeight: 110)
                .focused($focused)
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                )

            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Add comment") {
                    onSubmit(comment.trimmingCharacters(in: .whitespacesAndNewlines))
                }
                .keyboardShortcut(.defaultAction)
                .disabled(comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(16)
        .frame(width: 420)
        .onAppear { focused = true }
    }
}
