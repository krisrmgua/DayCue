import Foundation

/// How DayCue chooses which Jira issues to show in the menu.
enum JiraTicketSource: String, CaseIterable, Identifiable {
    case activeSprint
    case assignedToMe
    case inProgress
    case watching
    case customJQL

    var id: String { rawValue }

    var title: String {
        switch self {
        case .activeSprint: return "Active sprint"
        case .assignedToMe: return "Assigned to me"
        case .inProgress: return "In progress"
        case .watching: return "Watching"
        case .customJQL: return "Custom JQL"
        }
    }

    /// Short help under the Preferences picker.
    var detail: String {
        switch self {
        case .activeSprint:
            return "Newest open sprint (Scrum boards)."
        case .assignedToMe:
            return "Unresolved issues assigned to you (Kanban / no sprint)."
        case .inProgress:
            return "Your issues currently in an In Progress status."
        case .watching:
            return "Unresolved issues you are watching."
        case .customJQL:
            return "Any Jira Query Language filter you paste."
        }
    }

    /// Default menu section header when the fetch has no dynamic title.
    var listTitle: String {
        switch self {
        case .activeSprint: return "Active sprint"
        case .assignedToMe: return "Assigned to me"
        case .inProgress: return "In progress"
        case .watching: return "Watching"
        case .customJQL: return "Custom"
        }
    }
}
