import Foundation

public enum RuleField: String, Codable, Equatable, Hashable, Sendable {
    case identifier
    case hostname
    case title
}

public enum RuleOperator: String, Codable, Equatable, Hashable, Sendable {
    case equals
    case prefix
    case suffix
    case contains
}

public enum RuleMatchMode: String, Codable, Equatable, Hashable, Sendable {
    case all
    case any
}

public struct RuleCondition: Codable, Equatable, Hashable, Sendable {
    public let field: RuleField
    public let op: RuleOperator
    public let value: String

    public init(field: RuleField, op: RuleOperator, value: String) {
        self.field = field
        self.op = op
        self.value = value
    }

    public func normalizedValue() -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

public struct RuleSpec: Codable, Equatable, Hashable, Sendable {
    public let match: RuleMatchMode
    public let conditions: [RuleCondition]

    public init(match: RuleMatchMode = .any, conditions: [RuleCondition]) {
        self.match = match
        self.conditions = conditions
    }

    public func toJSONString() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(self)
        return String(decoding: data, as: UTF8.self)
    }

    public static func fromJSONString(_ json: String) throws -> RuleSpec {
        let data = Data(json.utf8)
        return try JSONDecoder().decode(RuleSpec.self, from: data)
    }
}

public enum RuleAuditSeverity: String, Codable, Equatable, Sendable {
    case error
    case warning
}

public enum RuleAuditKind: String, Codable, Equatable, Sendable {
    case invalidJSON = "invalid_json"
    case deadRule = "dead_rule"
    case shadowedRule = "shadowed_rule"
}

public struct RuleAuditIssue: Codable, Equatable, Sendable {
    public let kind: RuleAuditKind
    public let severity: RuleAuditSeverity
    public let projectID: String
    public let projectTitle: String
    public let shadowedByProjectID: String?
    public let message: String

    public init(
        kind: RuleAuditKind,
        severity: RuleAuditSeverity,
        projectID: String,
        projectTitle: String,
        shadowedByProjectID: String? = nil,
        message: String
    ) {
        self.kind = kind
        self.severity = severity
        self.projectID = projectID
        self.projectTitle = projectTitle
        self.shadowedByProjectID = shadowedByProjectID
        self.message = message
    }
}

public struct RuleAuditReport: Codable, Equatable, Sendable {
    public let auditedProjectCount: Int
    public let issues: [RuleAuditIssue]

    public var errorCount: Int {
        issues.filter { $0.severity == .error }.count
    }

    public var isClean: Bool {
        issues.isEmpty
    }

    public init(auditedProjectCount: Int, issues: [RuleAuditIssue]) {
        self.auditedProjectCount = auditedProjectCount
        self.issues = issues
    }
}

public struct RuleAssignmentChange: Codable, Equatable, Sendable {
    public let activityID: String
    public let previousProjectID: String?
    public let proposedProjectID: String?

    public init(activityID: String, previousProjectID: String?, proposedProjectID: String?) {
        self.activityID = activityID
        self.previousProjectID = previousProjectID
        self.proposedProjectID = proposedProjectID
    }
}

public enum RuleEngine {
    /// Deterministic precedence order: lower `rulePriority` wins, then `sortOrder`, then `id`.
    public static func orderedRuleProjects(from projects: [Project]) -> [Project] {
        projects
            .filter { ($0.ruleSpecJSON?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) }
            .sorted { lhs, rhs in
                if lhs.rulePriority != rhs.rulePriority {
                    return lhs.rulePriority < rhs.rulePriority
                }
                if lhs.sortOrder != rhs.sortOrder {
                    return lhs.sortOrder < rhs.sortOrder
                }
                return lhs.id < rhs.id
            }
    }

    public static func matches(
        spec: RuleSpec,
        applicationIdentifier: String,
        domain: String?,
        title: String?
    ) -> Bool {
        guard !spec.conditions.isEmpty else { return false }
        let normalizedApp = applicationIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let normalizedDomain = domain?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let normalizedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        func eval(_ condition: RuleCondition) -> Bool {
            let target: String?
            switch condition.field {
            case .identifier:
                target = normalizedApp
            case .hostname:
                target = normalizedDomain
            case .title:
                target = normalizedTitle
            }
            guard let target, !target.isEmpty else { return false }
            let expected = condition.normalizedValue()
            guard !expected.isEmpty else { return false }

            switch condition.op {
            case .equals:
                return target == expected
            case .prefix:
                return target.hasPrefix(expected)
            case .suffix:
                if condition.field == .hostname {
                    return target == expected || target.hasSuffix(".\(expected)")
                }
                return target.hasSuffix(expected)
            case .contains:
                return target.contains(expected)
            }
        }

        switch spec.match {
        case .all:
            return spec.conditions.allSatisfy(eval)
        case .any:
            return spec.conditions.contains(where: eval)
        }
    }

    public static func matchProjectID(
        for activity: AppActivity,
        application: Application,
        projects: [Project]
    ) -> String? {
        for project in orderedRuleProjects(from: projects) {
            guard let json = project.ruleSpecJSON,
                  let spec = try? RuleSpec.fromJSONString(json)
            else {
                continue
            }
            if matches(
                spec: spec,
                applicationIdentifier: application.identifier,
                domain: activity.domain,
                title: activity.title
            ) {
                return project.id
            }
        }
        return nil
    }

    public static func dryRunReassign(
        activities: [AppActivity],
        applicationsByID: [String: Application],
        projects: [Project]
    ) -> [RuleAssignmentChange] {
        var changes: [RuleAssignmentChange] = []
        for activity in activities where !activity.isDeleted {
            guard let app = applicationsByID[activity.applicationID] else { continue }
            let proposed = matchProjectID(for: activity, application: app, projects: projects)
            if proposed != activity.projectID {
                changes.append(
                    RuleAssignmentChange(
                        activityID: activity.id,
                        previousProjectID: activity.projectID,
                        proposedProjectID: proposed
                    )
                )
            }
        }
        return changes
    }

    /// Audits projects with `ruleSpecJSON` for invalid JSON, dead/contradictory rules,
    /// and shadowed rules where a higher-priority rule subsumes a lower-priority rule.
    public static func audit(projects: [Project]) -> RuleAuditReport {
        let ordered = orderedRuleProjects(from: projects)
        var issues: [RuleAuditIssue] = []
        var parsedSpecs: [(project: Project, spec: RuleSpec)] = []

        for project in ordered {
            guard let json = project.ruleSpecJSON else { continue }
            let spec: RuleSpec
            do {
                spec = try RuleSpec.fromJSONString(json)
            } catch {
                issues.append(
                    RuleAuditIssue(
                        kind: .invalidJSON,
                        severity: .error,
                        projectID: project.id,
                        projectTitle: project.title,
                        message: "Invalid ruleSpecJSON: \(error.localizedDescription)"
                    )
                )
                continue
            }

            if let deadReason = detectDeadRuleReason(spec: spec) {
                issues.append(
                    RuleAuditIssue(
                        kind: .deadRule,
                        severity: .error,
                        projectID: project.id,
                        projectTitle: project.title,
                        message: deadReason
                    )
                )
                continue
            }

            for prior in parsedSpecs {
                if subsumes(higher: prior.spec, lower: spec) {
                    issues.append(
                        RuleAuditIssue(
                            kind: .shadowedRule,
                            severity: .error,
                            projectID: project.id,
                            projectTitle: project.title,
                            shadowedByProjectID: prior.project.id,
                            message: "Rule for '\(project.title)' (priority \(project.rulePriority)) is shadowed by '\(prior.project.title)' (priority \(prior.project.rulePriority))."
                        )
                    )
                    break
                }
            }

            parsedSpecs.append((project, spec))
        }

        return RuleAuditReport(auditedProjectCount: ordered.count, issues: issues)
    }

    private static func detectDeadRuleReason(spec: RuleSpec) -> String? {
        if spec.conditions.isEmpty {
            return "Rule has no conditions and can never match."
        }
        for condition in spec.conditions {
            let value = condition.normalizedValue()
            if value.isEmpty {
                return "Rule contains an empty condition value for field '\(condition.field.rawValue)'."
            }
            if condition.field == .hostname && (value.contains("://") || value.contains("/") || value.contains("?")) {
                return "Hostname condition '\(condition.value)' must be a hostname only, not a full URL or path."
            }
        }
        if spec.match == .all {
            for field in [RuleField.identifier, RuleField.hostname, RuleField.title] {
                let exactValues = Set(
                    spec.conditions
                        .filter { $0.field == field && $0.op == .equals }
                        .map { $0.normalizedValue() }
                )
                if exactValues.count > 1 {
                    return "Contradictory 'all' conditions require field '\(field.rawValue)' to equal multiple distinct values."
                }
            }
        }
        return nil
    }

    private static func conditionSubsumes(higher a: RuleCondition, lower b: RuleCondition) -> Bool {
        guard a.field == b.field else { return false }
        let valA = a.normalizedValue()
        let valB = b.normalizedValue()
        if a.op == b.op && valA == valB {
            return true
        }
        switch a.op {
        case .equals:
            return false
        case .prefix:
            return (b.op == .equals || b.op == .prefix) && valB.hasPrefix(valA)
        case .suffix:
            if a.field == .hostname {
                return (b.op == .equals || b.op == .suffix) && (valB == valA || valB.hasSuffix(".\(valA)"))
            }
            return (b.op == .equals || b.op == .suffix) && valB.hasSuffix(valA)
        case .contains:
            return valB.contains(valA)
        }
    }

    /// Returns true if every activity matching `lower` is guaranteed to match `higher`.
    private static func subsumes(higher a: RuleSpec, lower b: RuleSpec) -> Bool {
        switch (a.match, b.match) {
        case (.all, .all):
            return a.conditions.allSatisfy { condA in
                b.conditions.contains { condB in conditionSubsumes(higher: condA, lower: condB) }
            }
        case (.any, .all):
            return a.conditions.contains { condA in
                b.conditions.contains { condB in conditionSubsumes(higher: condA, lower: condB) }
            }
        case (.any, .any):
            return b.conditions.allSatisfy { condB in
                a.conditions.contains { condA in conditionSubsumes(higher: condA, lower: condB) }
            }
        case (.all, .any):
            return b.conditions.allSatisfy { condB in
                a.conditions.allSatisfy { condA in conditionSubsumes(higher: condA, lower: condB) }
            }
        }
    }
}
