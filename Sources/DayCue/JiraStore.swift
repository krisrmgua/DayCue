import Foundation
import AppKit
import Combine

struct JiraCommentPreview: Identifiable, Equatable {
    let id: String
    let author: String
    let body: String
    let created: Date
}

struct JiraIssue: Identifiable, Equatable {
    var id: String { key }
    let key: String
    let summary: String
    let status: String
    /// Jira statusCategory.key: `new`, `indeterminate`, `done` (plus fallbacks).
    let statusCategory: String
    let issueType: String
    let updated: Date
    let activityLine: String
    /// Recent comments shown in the hover card (especially when activity mentions them).
    let recentComments: [JiraCommentPreview]
    /// Plain-text description from ADF (empty if unset).
    let descriptionText: String
    let storyPoints: Double?
    /// ISO date string `yyyy-MM-dd` when set.
    let dueDate: String?
    /// Parent epic/story key when set (TECH workflows often require this before In Progress).
    let parentKey: String?
    let browseURL: URL

    func withComments(_ comments: [JiraCommentPreview], activityLine: String) -> JiraIssue {
        JiraIssue(
            key: key,
            summary: summary,
            status: status,
            statusCategory: statusCategory,
            issueType: issueType,
            updated: updated,
            activityLine: activityLine,
            recentComments: comments,
            descriptionText: descriptionText,
            storyPoints: storyPoints,
            dueDate: dueDate,
            parentKey: parentKey,
            browseURL: browseURL
        )
    }
}

struct JiraTransitionOption: Identifiable, Equatable {
    let id: String
    let name: String
    let toStatus: String
    let toCategory: String
    let requiresComment: Bool
    let requiresResolution: Bool
    let resolutions: [JiraResolutionOption]
}

struct JiraResolutionOption: Identifiable, Equatable {
    let id: String
    let name: String
}

final class JiraStore: ObservableObject {
    @Published private(set) var issues: [JiraIssue] = []
    /// Section header in the menu (“Active sprint: …”, “Assigned to me”, …).
    @Published private(set) var listTitle: String?
    @Published private(set) var lastRefresh: Date?
    @Published private(set) var lastError: String?
    @Published private(set) var isLoading = false
    @Published private(set) var connectionStatus: String?

    private var refreshTimer: Timer?
    private static var cachedSprintFieldId: String?
    private static var cachedStoryPointsFieldId: String?
    /// When set, live refresh must not overwrite docs sample issues.
    private var docsCaptureIssuesLocked = false

    func start() {
        Task { await refresh() }
        let timer = Timer(timeInterval: 180, repeats: true) { [weak self] _ in
            Task { await self?.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    func stop() {
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    func refresh() async {
        if await MainActor.run(body: { self.docsCaptureIssuesLocked }) {
            return
        }

        guard Prefs.jiraEnabled else {
            await MainActor.run {
                self.issues = []
                self.listTitle = nil
                self.lastError = nil
                self.connectionStatus = nil
                self.isLoading = false
            }
            return
        }

        await MainActor.run { self.isLoading = true }

        do {
            let result = try await Self.fetchIssues()
            await MainActor.run {
                guard !self.docsCaptureIssuesLocked else {
                    self.isLoading = false
                    return
                }
                self.issues = result.issues
                self.listTitle = result.listTitle
                self.lastRefresh = Date()
                self.lastError = nil
                self.connectionStatus = "Connected · \(result.issues.count) issue\(result.issues.count == 1 ? "" : "s")"
                self.isLoading = false
            }
        } catch {
            await MainActor.run {
                guard !self.docsCaptureIssuesLocked else {
                    self.isLoading = false
                    return
                }
                self.lastError = error.localizedDescription
                self.connectionStatus = nil
                self.isLoading = false
            }
        }
    }

    /// Docs capture only — replace the ticket list with sample tickets (no live Jira).
    @MainActor
    func replaceSprintForDocs(issues: [JiraIssue], sprintName: String) {
        docsCaptureIssuesLocked = true
        self.issues = issues
        listTitle = "Active sprint: \(sprintName)"
        lastError = nil
        connectionStatus = "Connected · \(issues.count) issue\(issues.count == 1 ? "" : "s")"
        isLoading = false
        lastRefresh = Date()
        objectWillChange.send()
    }

    func testConnection() async -> String {
        do {
            let (email, site, token) = try Self.credentials()
            let url = site.appendingPathComponent("rest/api/3/myself")
            var req = URLRequest(url: url)
            req.setValue(Self.basicAuthHeader(email: email, token: token), forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse else {
                return "No HTTP response"
            }
            guard http.statusCode == 200 else {
                return "HTTP \(http.statusCode)"
            }
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            let name = json?["displayName"] as? String ?? email
            await MainActor.run { self.connectionStatus = "Connected as \(name)" }
            return "OK — \(name)"
        } catch {
            await MainActor.run { self.connectionStatus = nil }
            return error.localizedDescription
        }
    }

    /// Pull the newest comments for richer hover cards when search only embeds one.
    func refreshComments(for issueKey: String) async {
        do {
            let comments = try await Self.fetchRecentComments(issueKey: issueKey, limit: 5)
            guard !comments.isEmpty else { return }
            await MainActor.run {
                guard let idx = self.issues.firstIndex(where: { $0.key == issueKey }) else { return }
                let old = self.issues[idx]
                self.issues[idx] = old.withComments(
                    comments,
                    activityLine: Self.activityLine(
                        updated: old.updated,
                        totalComments: max(old.recentComments.count, comments.count),
                        comments: comments
                    )
                )
            }
        } catch {
            // Hover enrichment is best-effort.
        }
    }

    func transitions(for issueKey: String) async throws -> [JiraTransitionOption] {
        let (email, site, token) = try Self.credentials()
        let auth = Self.basicAuthHeader(email: email, token: token)
        var comps = URLComponents(
            url: site.appendingPathComponent("rest/api/3/issue/\(issueKey)/transitions"),
            resolvingAgainstBaseURL: false
        )!
        comps.queryItems = [URLQueryItem(name: "expand", value: "transitions.fields")]
        var req = URLRequest(url: comps.url!)
        req.setValue(auth, forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let raw = root["transitions"] as? [[String: Any]] else {
            let detail = String(data: data, encoding: .utf8) ?? ""
            throw JiraError.message("Could not load transitions. \(detail.prefix(160))")
        }

        return raw.compactMap { entry -> JiraTransitionOption? in
            guard let id = entry["id"] as? String,
                  let name = entry["name"] as? String else { return nil }
            let to = entry["to"] as? [String: Any] ?? [:]
            let toStatus = (to["name"] as? String) ?? name
            let toCategory = ((to["statusCategory"] as? [String: Any])?["key"] as? String)?
                .lowercased() ?? ""
            let fields = entry["fields"] as? [String: Any] ?? [:]

            let commentField = fields["comment"] as? [String: Any]
            let commentRequired = (commentField?["required"] as? Bool) == true
            // Done/cancelled workflows here often validate a comment even when the field
            // is not marked required in the transition payload.
            let doneLike = toCategory == "done"
                || toStatus.localizedCaseInsensitiveContains("done")
                || toStatus.localizedCaseInsensitiveContains("cancel")
                || name.localizedCaseInsensitiveContains("done")
                || name.localizedCaseInsensitiveContains("cancel")

            let resolutionField = fields["resolution"] as? [String: Any]
            let requiresResolution = (resolutionField?["required"] as? Bool) == true
            let resolutions: [JiraResolutionOption] = {
                guard let allowed = resolutionField?["allowedValues"] as? [[String: Any]] else {
                    return []
                }
                return allowed.compactMap { row in
                    guard let rid = row["id"] as? String,
                          let rname = row["name"] as? String else { return nil }
                    return JiraResolutionOption(id: rid, name: rname)
                }
            }()

            return JiraTransitionOption(
                id: id,
                name: name,
                toStatus: toStatus,
                toCategory: toCategory,
                requiresComment: commentRequired || doneLike,
                requiresResolution: requiresResolution,
                resolutions: resolutions
            )
        }
    }

    func applyTransition(
        issueKey: String,
        transition: JiraTransitionOption,
        comment: String?,
        resolutionId: String?
    ) async throws {
        let (email, site, token) = try Self.credentials()
        let auth = Self.basicAuthHeader(email: email, token: token)
        let url = site.appendingPathComponent("rest/api/3/issue/\(issueKey)/transitions")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(auth, forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")

        var body: [String: Any] = [
            "transition": ["id": transition.id]
        ]
        var fields: [String: Any] = [:]
        if transition.requiresResolution {
            guard let resolutionId, !resolutionId.isEmpty else {
                throw JiraError.message("Pick a resolution for \(transition.toStatus).")
            }
            fields["resolution"] = ["id": resolutionId]
        }
        if !fields.isEmpty {
            body["fields"] = fields
        }

        let trimmed = comment?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if transition.requiresComment {
            guard !trimmed.isEmpty else {
                throw JiraError.message("A comment is required for \(transition.name).")
            }
        }
        if !trimmed.isEmpty {
            body["update"] = [
                "comment": [[
                    "add": [
                        "body": Self.adfDocument(trimmed)
                    ]
                ]]
            ]
        }

        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw JiraError.message("No HTTP response from Jira.")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw JiraError.message(Self.humanizeTransitionError(data: data, status: http.statusCode))
        }

        await refresh()
    }

    /// POST a plain-text comment on the issue (ADF paragraph).
    func addComment(issueKey: String, body: String) async throws {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw JiraError.message("Comment is empty.")
        }
        let (email, site, token) = try Self.credentials()
        let auth = Self.basicAuthHeader(email: email, token: token)
        let url = site.appendingPathComponent("rest/api/3/issue/\(issueKey)/comment")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(auth, forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let payload: [String: Any] = [
            "body": Self.adfDocument(trimmed)
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw JiraError.message("No HTTP response from Jira.")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw JiraError.message(Self.humanizeTransitionError(data: data, status: http.statusCode))
        }
        await refreshComments(for: issueKey)
        await refresh()
    }

    /// Pull Jira `errorMessages` into a short, actionable string.
    private static func humanizeTransitionError(data: Data, status: Int) -> String {
        if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let messages = (root["errorMessages"] as? [String]) ?? []
            let fieldErrors = (root["errors"] as? [String: String]) ?? [:]
            let joined = (messages + fieldErrors.map { "\($0.key): \($0.value)" })
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            if !joined.isEmpty {
                if joined.localizedCaseInsensitiveContains("parent") {
                    return "Jira needs a Parent issue on this ticket before that status change. Open it in Jira, set Parent, then retry."
                }
                return joined
            }
        }
        let detail = String(data: data, encoding: .utf8) ?? ""
        return "Transition failed HTTP \(status). \(detail.prefix(180))"
    }

    // MARK: - API

    private static func credentials() throws -> (email: String, site: URL, token: String) {
        let email = Prefs.jiraAccountEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !email.isEmpty else {
            throw JiraError.message("Set your Atlassian email in Preferences (Jira).")
        }
        guard let token = JiraKeychain.apiToken(account: email) else {
            throw JiraError.message("No API token saved. Open Preferences → Jira and paste your Atlassian token.")
        }

        let siteRaw = Prefs.jiraSiteURL
        guard !siteRaw.isEmpty else {
            throw JiraError.message("Set your Jira site URL in Preferences (e.g. https://your-site.atlassian.net).")
        }
        guard let site = URL(string: siteRaw), site.scheme == "https" else {
            throw JiraError.message("Invalid Jira site URL. Use https://your-site.atlassian.net")
        }
        return (email, site, token)
    }

    private static func basicAuthHeader(email: String, token: String) -> String {
        let raw = "\(email):\(token)"
        let b64 = Data(raw.utf8).base64EncodedString()
        return "Basic \(b64)"
    }

    private static func adfDocument(_ text: String) -> [String: Any] {
        [
            "type": "doc",
            "version": 1,
            "content": [[
                "type": "paragraph",
                "content": [[
                    "type": "text",
                    "text": text
                ]]
            ]]
        ]
    }

    private static func buildJQL(source: JiraTicketSource) throws -> String {
        switch source {
        case .activeSprint:
            if Prefs.jiraAssignedToMeOnly {
                return "assignee = currentUser() AND sprint in openSprints() ORDER BY updated DESC"
            }
            return "sprint in openSprints() ORDER BY updated DESC"
        case .assignedToMe:
            return "assignee = currentUser() AND resolution = Unresolved ORDER BY updated DESC"
        case .inProgress:
            return "assignee = currentUser() AND statusCategory = \"In Progress\" ORDER BY updated DESC"
        case .watching:
            return "watcher = currentUser() AND resolution = Unresolved ORDER BY updated DESC"
        case .customJQL:
            let q = Prefs.jiraCustomJQL.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !q.isEmpty else {
                throw JiraError.message("Set a JQL query in Preferences.")
            }
            return q
        }
    }

    private static func listTitle(for source: JiraTicketSource, sprintName: String?) -> String {
        switch source {
        case .activeSprint:
            if let sprintName, !sprintName.isEmpty {
                return "Active sprint: \(sprintName)"
            }
            return source.listTitle
        case .customJQL:
            let q = Prefs.jiraCustomJQL.trimmingCharacters(in: .whitespacesAndNewlines)
            if q.isEmpty { return source.listTitle }
            let compact = q.replacingOccurrences(of: "\n", with: " ")
            if compact.count <= 42 { return compact }
            return String(compact.prefix(41)) + "…"
        default:
            return source.listTitle
        }
    }

    private static func fetchIssues() async throws -> (issues: [JiraIssue], listTitle: String) {
        let source = Prefs.jiraTicketSource
        let jql = try buildJQL(source: source)

        let (email, site, token) = try credentials()
        let auth = basicAuthHeader(email: email, token: token)
        let needsSprintField = source == .activeSprint
        let sprintFieldId = needsSprintField
            ? try await resolveSprintFieldId(site: site, auth: auth)
            : nil
        let storyPointsFieldId = try await resolveStoryPointsFieldId(site: site, auth: auth)

        var fields = ["summary", "status", "updated", "issuetype", "comment", "description", "duedate", "parent"]
        if let sprintFieldId {
            fields.append(sprintFieldId)
        }
        if let storyPointsFieldId {
            fields.append(storyPointsFieldId)
        }

        let url = site.appendingPathComponent("rest/api/3/search/jql")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(auth, forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // Active sprint: pull extra rows so we can drop leftovers from older still-open
        // sprints (e.g. Sprint 70 lingering while Sprint 71 is the real current one).
        let maxResults = source == .activeSprint
            ? max(Prefs.jiraMaxIssues, 40)
            : Prefs.jiraMaxIssues
        let body: [String: Any] = [
            "jql": jql,
            "maxResults": maxResults,
            "fields": fields
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw JiraError.message("No HTTP response from Jira.")
        }
        guard http.statusCode == 200 else {
            let detail = String(data: data, encoding: .utf8) ?? ""
            throw JiraError.message("Jira search HTTP \(http.statusCode). \(detail.prefix(180))")
        }

        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawIssues = root["issues"] as? [[String: Any]] else {
            throw JiraError.message("Unexpected Jira search payload.")
        }

        let dateParser = ISO8601DateFormatter()
        dateParser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let dateParserNoFrac = ISO8601DateFormatter()
        dateParserNoFrac.formatOptions = [.withInternetDateTime]

        struct Row {
            let issue: JiraIssue
            let sprintId: Int?
            let sprintName: String?
            let sprintStart: Date?
        }

        var sprintMeta: [String: (id: Int?, start: Date?)] = [:]

        let rows: [Row] = rawIssues.compactMap { issue -> Row? in
            guard let key = issue["key"] as? String,
                  let fields = issue["fields"] as? [String: Any],
                  let summary = fields["summary"] as? String else {
                return nil
            }
            let statusObj = fields["status"] as? [String: Any]
            let status = (statusObj?["name"] as? String) ?? "Unknown"
            let category = ((statusObj?["statusCategory"] as? [String: Any])?["key"] as? String)?
                .lowercased() ?? ""
            let issueType = ((fields["issuetype"] as? [String: Any])?["name"] as? String) ?? ""
            let updatedRaw = fields["updated"] as? String ?? ""
            let updated = dateParser.date(from: updatedRaw)
                ?? dateParserNoFrac.date(from: updatedRaw)
                ?? Date.distantPast
            let commentField = fields["comment"] as? [String: Any]
            let parsed = parseComments(
                commentField: commentField,
                dateParser: dateParser,
                dateParserNoFrac: dateParserNoFrac
            )
            let activity = activityLine(
                updated: updated,
                totalComments: parsed.total,
                comments: parsed.comments
            )
            let browse = site.appendingPathComponent("browse").appendingPathComponent(key)

            let sprint = sprintFieldId.flatMap {
                pickActiveSprint(from: fields[$0], dateParser: dateParser, dateParserNoFrac: dateParserNoFrac)
            }
            if let sprint {
                let existing = sprintMeta[sprint.name]
                let start = [existing?.start, sprint.start].compactMap { $0 }.max()
                sprintMeta[sprint.name] = (sprint.id ?? existing?.id, start)
            }

            let descriptionText = flattenADF(fields["description"])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let dueDate = (fields["duedate"] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let parentKey = ((fields["parent"] as? [String: Any])?["key"] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let storyPoints: Double? = {
                guard let storyPointsFieldId, let raw = fields[storyPointsFieldId] else { return nil }
                if let n = raw as? Double { return n }
                if let n = raw as? Int { return Double(n) }
                if let n = raw as? NSNumber { return n.doubleValue }
                return nil
            }()

            let jiraIssue = JiraIssue(
                key: key,
                summary: summary,
                status: status,
                statusCategory: category,
                issueType: issueType,
                updated: updated,
                activityLine: activity,
                recentComments: parsed.comments,
                descriptionText: descriptionText,
                storyPoints: storyPoints,
                dueDate: (dueDate?.isEmpty == false) ? dueDate : nil,
                parentKey: (parentKey?.isEmpty == false) ? parentKey : nil,
                browseURL: browse
            )
            return Row(
                issue: jiraIssue,
                sprintId: sprint?.id,
                sprintName: sprint?.name,
                sprintStart: sprint?.start
            )
        }

        let issues: [JiraIssue]
        let sprintName: String?
        if source == .activeSprint {
            // Prefer the newest active sprint by start date (not ticket count), so an
            // unfinished previous sprint does not pollute the current board list.
            let currentSprintName = sprintMeta.max { a, b in
                (a.value.start ?? .distantPast) < (b.value.start ?? .distantPast)
            }?.key
            let currentSprintId = currentSprintName.flatMap { sprintMeta[$0]?.id }

            let filtered = rows.filter { row in
                if let currentSprintId, let rowId = row.sprintId {
                    return rowId == currentSprintId
                }
                if let currentSprintName, let name = row.sprintName {
                    return name == currentSprintName
                }
                return true
            }
            issues = Array(filtered.prefix(Prefs.jiraMaxIssues).map(\.issue))
            sprintName = currentSprintName
        } else {
            issues = Array(rows.prefix(Prefs.jiraMaxIssues).map(\.issue))
            sprintName = nil
        }

        return (issues, listTitle(for: source, sprintName: sprintName))
    }

    /// Resolve GreenHopper Sprint custom field once per process.
    private static func resolveSprintFieldId(site: URL, auth: String) async throws -> String? {
        if let cachedSprintFieldId { return cachedSprintFieldId }
        let fields = try await loadFields(site: site, auth: auth)
        let match = fields.first { field in
            let schema = field["schema"] as? [String: Any]
            let custom = (schema?["custom"] as? String) ?? ""
            return custom.contains("gh-sprint")
        }
        let id = match?["id"] as? String
        cachedSprintFieldId = id
        return id
    }

    private static func resolveStoryPointsFieldId(site: URL, auth: String) async throws -> String? {
        if let cachedStoryPointsFieldId { return cachedStoryPointsFieldId }
        let fields = try await loadFields(site: site, auth: auth)
        // Prefer classic "Story Points" float, then JSW estimate field.
        let match = fields.first { field in
            let name = ((field["name"] as? String) ?? "").lowercased()
            return name == "story points"
        } ?? fields.first { field in
            let schema = field["schema"] as? [String: Any]
            let custom = (schema?["custom"] as? String) ?? ""
            return custom.contains("jsw-story-points")
        }
        let id = match?["id"] as? String ?? "customfield_10004"
        cachedStoryPointsFieldId = id
        return id
    }

    private static var cachedFieldsPayload: [[String: Any]]?

    private static func loadFields(site: URL, auth: String) async throws -> [[String: Any]] {
        if let cachedFieldsPayload { return cachedFieldsPayload }
        let url = site.appendingPathComponent("rest/api/3/field")
        var req = URLRequest(url: url)
        req.setValue(auth, forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let fields = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return cachedFieldsPayload ?? []
        }
        cachedFieldsPayload = fields
        return fields
    }

    private static func pickActiveSprint(
        from raw: Any?,
        dateParser: ISO8601DateFormatter,
        dateParserNoFrac: ISO8601DateFormatter
    ) -> (id: Int?, name: String, start: Date?)? {
        let entries: [[String: Any]]
        if let arr = raw as? [[String: Any]] {
            entries = arr
        } else if let one = raw as? [String: Any] {
            entries = [one]
        } else {
            return nil
        }

        let active = entries.filter { (($0["state"] as? String) ?? "").lowercased() == "active" }
        let pool = active.isEmpty ? entries : active

        let ranked: [(id: Int?, name: String, start: Date?)] = pool.compactMap { entry in
            guard let name = entry["name"] as? String, !name.isEmpty else { return nil }
            let id = entry["id"] as? Int
            let startRaw = entry["startDate"] as? String ?? ""
            let start = dateParser.date(from: startRaw) ?? dateParserNoFrac.date(from: startRaw)
            return (id, name, start)
        }
        return ranked.max { a, b in
            (a.start ?? .distantPast) < (b.start ?? .distantPast)
        }
    }

    private static func parseComments(
        commentField: [String: Any]?,
        dateParser: ISO8601DateFormatter,
        dateParserNoFrac: ISO8601DateFormatter
    ) -> (total: Int, comments: [JiraCommentPreview]) {
        let total = commentField?["total"] as? Int ?? 0
        let raw = commentField?["comments"] as? [[String: Any]] ?? []
        let comments: [JiraCommentPreview] = raw.suffix(5).compactMap { entry in
            let id = (entry["id"] as? String) ?? UUID().uuidString
            let author = ((entry["author"] as? [String: Any])?["displayName"] as? String) ?? "Someone"
            let createdRaw = entry["created"] as? String ?? ""
            let created = dateParser.date(from: createdRaw)
                ?? dateParserNoFrac.date(from: createdRaw)
                ?? Date.distantPast
            let body = flattenADF(entry["body"]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !body.isEmpty else { return nil }
            return JiraCommentPreview(id: id, author: author, body: body, created: created)
        }
        return (total, Array(comments))
    }

    private static func fetchRecentComments(issueKey: String, limit: Int) async throws -> [JiraCommentPreview] {
        let (email, site, token) = try credentials()
        let auth = basicAuthHeader(email: email, token: token)
        var comps = URLComponents(
            url: site.appendingPathComponent("rest/api/3/issue/\(issueKey)/comment"),
            resolvingAgainstBaseURL: false
        )!
        comps.queryItems = [
            URLQueryItem(name: "orderBy", value: "-created"),
            URLQueryItem(name: "maxResults", value: String(limit))
        ]
        var req = URLRequest(url: comps.url!)
        req.setValue(auth, forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return []
        }
        let dateParser = ISO8601DateFormatter()
        dateParser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let dateParserNoFrac = ISO8601DateFormatter()
        dateParserNoFrac.formatOptions = [.withInternetDateTime]
        let parsed = parseComments(
            commentField: root,
            dateParser: dateParser,
            dateParserNoFrac: dateParserNoFrac
        )
        // API returns newest-first with orderBy=-created; keep chronological for display.
        return parsed.comments.sorted { $0.created < $1.created }
    }

    fileprivate static func activityLine(
        updated: Date,
        totalComments: Int,
        comments: [JiraCommentPreview]
    ) -> String {
        let stamp = shortDate(updated)
        let recent = comments.filter { abs($0.created.timeIntervalSince(updated)) < 180 }
        if !recent.isEmpty {
            let n = recent.count
            return "\(stamp) · \(n) new comment\(n == 1 ? "" : "s")"
        }
        if totalComments > 0 {
            return "\(stamp) · \(totalComments) comment\(totalComments == 1 ? "" : "s")"
        }
        return stamp
    }

    /// ADF → readable multiline text (paragraphs, headings, bullets, inline marks).
    static func flattenADF(_ node: Any?) -> String {
        guard let node else { return "" }
        if let s = node as? String {
            return s.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let dict = node as? [String: Any] else { return "" }
        return formatADFNode(dict)
            .replacingOccurrences(of: "[ \\t]+\\n", with: "\n", options: .regularExpression)
            .replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func formatADFNode(_ node: [String: Any]) -> String {
        let type = (node["type"] as? String) ?? ""
        let content = node["content"] as? [Any]

        switch type {
        case "doc":
            return joinADFBlocks(content)
        case "paragraph":
            return formatADFInline(content)
        case "heading":
            let level = max(1, min((node["attrs"] as? [String: Any])?["level"] as? Int ?? 2, 3))
            let text = formatADFInline(content)
            guard !text.isEmpty else { return "" }
            return String(repeating: "#", count: level) + " " + text
        case "bulletList":
            return formatADFList(content, ordered: false)
        case "orderedList":
            return formatADFList(content, ordered: true)
        case "listItem":
            return joinADFBlocks(content)
        case "blockquote":
            return joinADFBlocks(content)
                .split(separator: "\n", omittingEmptySubsequences: false)
                .map { "> \($0)" }
                .joined(separator: "\n")
        case "codeBlock":
            let code = formatADFInline(content)
            return "```\n\(code)\n```"
        case "rule":
            return "---"
        case "hardBreak":
            return "\n"
        case "text":
            return formatADFTextNode(node)
        case "mention":
            let attrs = node["attrs"] as? [String: Any]
            let label = (attrs?["text"] as? String)
                ?? (attrs?["id"] as? String)
                ?? "user"
            return label.hasPrefix("@") ? label : "@\(label)"
        case "emoji":
            let attrs = node["attrs"] as? [String: Any]
            return (attrs?["text"] as? String)
                ?? (attrs?["shortName"] as? String)
                ?? ""
        case "inlineCard", "blockCard", "embedCard":
            if let url = (node["attrs"] as? [String: Any])?["url"] as? String {
                return url
            }
            return formatADFInline(content)
        case "mediaSingle", "mediaGroup", "media":
            return ""
        case "table":
            return joinADFBlocks(content)
        case "tableRow":
            let cells = (content ?? []).compactMap { $0 as? [String: Any] }.map { formatADFNode($0) }
            return cells.joined(separator: " | ")
        case "tableHeader", "tableCell":
            return formatADFInline(content).replacingOccurrences(of: "\n", with: " ")
        default:
            if content != nil {
                return joinADFBlocks(content)
            }
            return formatADFInline(content)
        }
    }

    private static func joinADFBlocks(_ content: [Any]?) -> String {
        guard let content else { return "" }
        return content
            .compactMap { $0 as? [String: Any] }
            .map { formatADFNode($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
    }

    private static func formatADFList(_ content: [Any]?, ordered: Bool) -> String {
        guard let content else { return "" }
        var lines: [String] = []
        for (index, item) in content.enumerated() {
            guard let dict = item as? [String: Any] else { continue }
            let body = formatADFNode(dict).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !body.isEmpty else { continue }
            let prefix = ordered ? "\(index + 1). " : "- "
            let parts = body.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            guard let first = parts.first else { continue }
            lines.append(prefix + first)
            for rest in parts.dropFirst() {
                lines.append(rest.isEmpty ? "" : "  " + rest)
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func formatADFInline(_ content: [Any]?) -> String {
        guard let content else { return "" }
        return content.compactMap { child -> String? in
            if let dict = child as? [String: Any] {
                return formatADFNode(dict)
            }
            if let s = child as? String { return s }
            return nil
        }.joined()
    }

    private static func formatADFTextNode(_ node: [String: Any]) -> String {
        var text = node["text"] as? String ?? ""
        guard !text.isEmpty else { return "" }
        let marks = node["marks"] as? [[String: Any]] ?? []
        // Escape markdown-ish characters in the raw text before wrapping marks.
        let escaped = text
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "*", with: "\\*")
            .replacingOccurrences(of: "_", with: "\\_")
            .replacingOccurrences(of: "`", with: "\\`")
            .replacingOccurrences(of: "[", with: "\\[")
        text = escaped
        for mark in marks {
            switch mark["type"] as? String {
            case "strong":
                text = "**\(text)**"
            case "em":
                text = "_\(text)_"
            case "code":
                text = "`\(text)`"
            case "strike":
                text = "~~\(text)~~"
            case "link":
                if let href = (mark["attrs"] as? [String: Any])?["href"] as? String, !href.isEmpty {
                    text = "[\(text)](\(href))"
                }
            default:
                break
            }
        }
        return text
    }

    private static func shortDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "M/d/yy"
        return f.string(from: date)
    }
}

private enum JiraError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self {
        case .message(let s): return s
        }
    }
}
