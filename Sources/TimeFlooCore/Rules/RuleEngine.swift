import Foundation

public enum RuleAuditSeverity: String, Codable, Equatable, Sendable {
    case error
    case warning
}

public enum RuleAuditKind: String, Codable, Equatable, Sendable {
    case invalidSpec = "invalid_spec"
    case maxDepthExceeded = "max_depth_exceeded"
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
    public static let maxNestingDepth = RuleSpec.maxNestingDepth

    /// Deterministic precedence order: lower `rulePriority` wins, then `sortOrder`, then `id`.
    public static func orderedRuleProjects(from projects: [Project]) -> [Project] {
        projects
            .filter { $0.ruleSpec != nil }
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
        domain: String? = nil,
        title: String? = nil,
        path: String? = nil,
        platform: Platform = .macos,
        source: ActivitySource = .native
    ) -> Bool {
        guard spec.schemaVersion == RuleSpec.currentSchemaVersion else {
            return false
        }
        guard spec.maxDepth() <= maxNestingDepth else {
            return false
        }
        return evalNode(
            spec.predicate,
            depth: 1,
            applicationIdentifier: applicationIdentifier,
            domain: domain,
            title: title,
            path: path,
            platform: platform,
            source: source
        )
    }

    public static func matchProjectID(
        for activity: AppActivity,
        application: Application,
        projects: [Project]
    ) -> String? {
        for project in orderedRuleProjects(from: projects) {
            guard let spec = project.ruleSpec else { continue }
            if matches(
                spec: spec,
                applicationIdentifier: application.identifier,
                domain: activity.domain,
                title: activity.title,
                path: activity.path,
                platform: application.platform,
                source: activity.source
            ) {
                return project.id
            }
        }
        return nil
    }

    /// Computes retroactive rule reassignment proposals without mutating activities.
    /// Activities with `projectAssignmentSource == .manual` or `isProjectLocked == true`
    /// are protected and skipped unless `forceOverrideManual` is explicitly `true`.
    public static func dryRunReassign(
        activities: [AppActivity],
        applicationsByID: [String: Application],
        projects: [Project],
        forceOverrideManual: Bool = false
    ) -> [RuleAssignmentChange] {
        var changes: [RuleAssignmentChange] = []
        for activity in activities where !activity.isDeleted {
            if !forceOverrideManual && (activity.projectAssignmentSource == .manual || activity.isProjectLocked) {
                continue
            }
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

    /// Audits projects with `ruleSpec` for schemaVersion/depth violations, dead/contradictory rules,
    /// and shadowed rules where a higher-priority rule subsumes a lower-priority rule.
    public static func audit(projects: [Project]) -> RuleAuditReport {
        let ordered = orderedRuleProjects(from: projects)
        var issues: [RuleAuditIssue] = []
        var validSpecs: [(project: Project, spec: RuleSpec)] = []

        for project in ordered {
            guard let spec = project.ruleSpec else { continue }

            if spec.schemaVersion != RuleSpec.currentSchemaVersion {
                issues.append(
                    RuleAuditIssue(
                        kind: .invalidSpec,
                        severity: .error,
                        projectID: project.id,
                        projectTitle: project.title,
                        message: "Unsupported ruleSpec schemaVersion '\(spec.schemaVersion)'; expected '\(RuleSpec.currentSchemaVersion)'."
                    )
                )
                continue
            }

            let depth = spec.maxDepth()
            if depth > maxNestingDepth {
                issues.append(
                    RuleAuditIssue(
                        kind: .maxDepthExceeded,
                        severity: .error,
                        projectID: project.id,
                        projectTitle: project.title,
                        message: "Rule AST nesting depth \(depth) exceeds maximum allowed depth of \(maxNestingDepth)."
                    )
                )
                continue
            }

            if let deadReason = detectDeadNodeReason(node: spec.predicate) {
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

            for prior in validSpecs {
                if subsumes(higher: prior.spec.predicate, lower: spec.predicate) {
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

            validSpecs.append((project, spec))
        }

        return RuleAuditReport(auditedProjectCount: ordered.count, issues: issues)
    }

    // MARK: - Recursive Evaluation

    private static func evalNode(
        _ node: RuleNode,
        depth: Int,
        applicationIdentifier: String,
        domain: String?,
        title: String?,
        path: String?,
        platform: Platform,
        source: ActivitySource
    ) -> Bool {
        guard depth <= maxNestingDepth else { return false }

        switch node {
        case .all(let children):
            guard !children.isEmpty else { return false }
            return children.allSatisfy {
                evalNode(
                    $0,
                    depth: depth + 1,
                    applicationIdentifier: applicationIdentifier,
                    domain: domain,
                    title: title,
                    path: path,
                    platform: platform,
                    source: source
                )
            }
        case .any(let children):
            guard !children.isEmpty else { return false }
            return children.contains {
                evalNode(
                    $0,
                    depth: depth + 1,
                    applicationIdentifier: applicationIdentifier,
                    domain: domain,
                    title: title,
                    path: path,
                    platform: platform,
                    source: source
                )
            }
        case .not(let child):
            return !evalNode(
                child,
                depth: depth + 1,
                applicationIdentifier: applicationIdentifier,
                domain: domain,
                title: title,
                path: path,
                platform: platform,
                source: source
            )
        case .matcher(let matcher):
            return evalMatcher(
                matcher,
                applicationIdentifier: applicationIdentifier,
                domain: domain,
                title: title,
                path: path,
                platform: platform,
                source: source
            )
        }
    }

    private static func evalMatcher(
        _ matcher: RuleMatcher,
        applicationIdentifier: String,
        domain: String?,
        title: String?,
        path: String?,
        platform: Platform,
        source: ActivitySource
    ) -> Bool {
        switch matcher {
        case .stringOp(let field, let op, let expected, let caseSensitive):
            let target = stringValue(for: field, applicationIdentifier: applicationIdentifier, title: title, path: path)
            return matchString(target: target, op: op, expected: expected, caseSensitive: caseSensitive ?? false, isDomain: false)

        case .stringIn(let field, let expectedValues, let caseSensitive):
            guard let target = stringValue(for: field, applicationIdentifier: applicationIdentifier, title: title, path: path),
                  !expectedValues.isEmpty
            else { return false }
            let cs = caseSensitive ?? false
            let lhs = cs ? target : target.lowercased()
            return expectedValues.contains { candidate in
                let rhs = cs ? candidate : candidate.lowercased()
                return lhs == rhs
            }

        case .domainOp(let op, let expected, let caseSensitive):
            let stringOp: StringMatchOp
            switch op {
            case .equals: stringOp = .equals
            case .contains: stringOp = .contains
            case .prefix: stringOp = .prefix
            case .suffix: stringOp = .suffix
            }
            return matchString(target: domain, op: stringOp, expected: expected, caseSensitive: caseSensitive ?? false, isDomain: true)

        case .domainRegex(let pattern, let caseSensitive):
            return matchString(target: domain, op: .regex, expected: pattern, caseSensitive: caseSensitive ?? false, isDomain: true)

        case .domainIn(let expectedDomains, let caseSensitive):
            guard let domain, !domain.isEmpty, !expectedDomains.isEmpty else { return false }
            let cs = caseSensitive ?? false
            let lhs = cs ? domain : domain.lowercased()
            return expectedDomains.contains { candidate in
                let rhs = cs ? candidate : candidate.lowercased()
                return lhs == rhs
            }

        case .isNull(let field, let expectNull):
            let val: String?
            switch field {
            case .applicationIdentifier:
                val = applicationIdentifier.isEmpty ? nil : applicationIdentifier
            case .domain:
                val = domain
            case .title:
                val = title
            case .path:
                val = path
            }
            return (val == nil) == expectNull

        case .platformEquals(let expected):
            return platform == expected

        case .platformIn(let expected):
            return expected.contains(platform)

        case .sourceEquals(let expected):
            return source == expected

        case .sourceIn(let expected):
            return expected.contains(source)
        }
    }

    private static func stringValue(
        for field: RuleStringField,
        applicationIdentifier: String,
        title: String?,
        path: String?
    ) -> String? {
        switch field {
        case .applicationIdentifier:
            return applicationIdentifier
        case .title:
            return title
        case .path:
            return path
        }
    }

    private static func matchString(
        target: String?,
        op: StringMatchOp,
        expected: String,
        caseSensitive: Bool,
        isDomain: Bool
    ) -> Bool {
        guard let rawTarget = target, !rawTarget.isEmpty, !expected.isEmpty else { return false }

        if op == .regex {
            let options: NSRegularExpression.Options = caseSensitive ? [] : [.caseInsensitive]
            guard let regex = try? NSRegularExpression(pattern: expected, options: options) else {
                return false
            }
            let range = NSRange(rawTarget.startIndex..<rawTarget.endIndex, in: rawTarget)
            return regex.firstMatch(in: rawTarget, options: [], range: range) != nil
        }

        let lhs = caseSensitive ? rawTarget : rawTarget.lowercased()
        let rhs = caseSensitive ? expected : expected.lowercased()

        switch op {
        case .equals:
            return lhs == rhs
        case .contains:
            return lhs.contains(rhs)
        case .prefix:
            return lhs.hasPrefix(rhs)
        case .suffix:
            if isDomain {
                return lhs == rhs || lhs.hasSuffix(".\(rhs)")
            }
            return lhs.hasSuffix(rhs)
        case .regex:
            return false
        }
    }

    // MARK: - Dead Rule Detection

    private static func isInvalidHostname(_ value: String) -> Bool {
        value.isEmpty
            || value.contains("://")
            || value.contains("/")
            || value.contains("?")
            || value.contains("#")
            || value.contains(":")
            || value.rangeOfCharacter(from: .whitespacesAndNewlines) != nil
    }

    private static func detectDeadNodeReason(node: RuleNode) -> String? {
        switch node {
        case .all(let children):
            if children.isEmpty {
                return "Rule 'all' node has no children and can never match."
            }
            for child in children {
                if let reason = detectDeadNodeReason(node: child) {
                    return reason
                }
            }
            if let contradiction = detectAllContradiction(children: children) {
                return contradiction
            }
            return nil

        case .any(let children):
            if children.isEmpty {
                return "Rule 'any' node has no children and can never match."
            }
            for child in children {
                if let reason = detectDeadNodeReason(node: child) {
                    return reason
                }
            }
            return nil

        case .not(let child):
            return detectDeadNodeReason(node: child)

        case .matcher(let matcher):
            return detectDeadMatcherReason(matcher)
        }
    }

    private static func detectDeadMatcherReason(_ matcher: RuleMatcher) -> String? {
        switch matcher {
        case .stringOp(let field, let op, let value, _):
            if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "Rule contains an empty value for field '\(field.rawValue)'."
            }
            if op == .regex, (try? NSRegularExpression(pattern: value, options: [])) == nil {
                return "Rule contains an invalid regular expression '\(value)' for field '\(field.rawValue)'."
            }
            return nil

        case .stringIn(let field, let values, _):
            if values.isEmpty {
                return "Rule 'in' matcher for '\(field.rawValue)' has an empty value list."
            }
            if values.contains(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
                return "Rule 'in' matcher for '\(field.rawValue)' contains an empty string."
            }
            return nil

        case .domainOp(_, let value, _):
            if isInvalidHostname(value) {
                return "Domain condition '\(value)' must be a hostname only, not a full URL, path, port, or whitespace."
            }
            return nil

        case .domainRegex(let pattern, _):
            if pattern.isEmpty {
                return "Domain regex pattern cannot be empty."
            }
            if (try? NSRegularExpression(pattern: pattern, options: [])) == nil {
                return "Domain regex pattern '\(pattern)' is invalid."
            }
            return nil

        case .domainIn(let values, _):
            if values.isEmpty {
                return "Domain 'in' matcher has an empty value list."
            }
            for value in values where isInvalidHostname(value) {
                return "Domain condition '\(value)' must be a hostname only, not a full URL, path, port, or whitespace."
            }
            return nil

        case .isNull:
            return nil

        case .platformEquals:
            return nil

        case .platformIn(let values):
            return values.isEmpty ? "Platform 'in' matcher has an empty value list." : nil

        case .sourceEquals:
            return nil

        case .sourceIn(let values):
            return values.isEmpty ? "Source 'in' matcher has an empty value list." : nil
        }
    }

    private static func detectAllContradiction(children: [RuleNode]) -> String? {
        // Check direct x AND not(x)
        let childSet = Set(children)
        for child in children {
            if case .not(let inner) = child, childSet.contains(inner) {
                return "Contradictory 'all' node requires a predicate and its negation simultaneously."
            }
        }

        // Check multiple distinct exact equals on the same field
        var exactValuesByField: [String: Set<String>] = [:]
        for child in children {
            guard case .matcher(let matcher) = child else { continue }
            switch matcher {
            case .stringOp(let field, .equals, let value, _):
                exactValuesByField[field.rawValue, default: []].insert(value.lowercased())
            case .domainOp(.equals, let value, _):
                exactValuesByField["domain", default: []].insert(value.lowercased())
            case .platformEquals(let platform):
                exactValuesByField["platform", default: []].insert(platform.rawValue)
            case .sourceEquals(let source):
                exactValuesByField["source", default: []].insert(source.rawValue)
            default:
                break
            }
        }

        for (field, values) in exactValuesByField where values.count > 1 {
            return "Contradictory 'all' conditions require field '\(field)' to equal multiple distinct values."
        }
        return nil
    }

    // MARK: - Subsumption (Shadowed Rule Detection)

    /// Returns true if every activity matching `lower` is guaranteed to match `higher`.
    private static func subsumes(higher a: RuleNode, lower b: RuleNode) -> Bool {
        if a == b { return true }

        switch (a, b) {
        case (.all(let childrenA), _):
            return childrenA.allSatisfy { subsumes(higher: $0, lower: b) }

        case (_, .any(let childrenB)):
            return childrenB.allSatisfy { subsumes(higher: a, lower: $0) }

        case (.any(let childrenA), _):
            return childrenA.contains { subsumes(higher: $0, lower: b) }

        case (_, .all(let childrenB)):
            return childrenB.contains { subsumes(higher: a, lower: $0) }

        case (.not(let innerA), .not(let innerB)):
            return subsumes(higher: innerB, lower: innerA)

        case (.matcher(let mA), .matcher(let mB)):
            return matcherSubsumes(higher: mA, lower: mB)

        default:
            return false
        }
    }

    private static func matcherSubsumes(higher a: RuleMatcher, lower b: RuleMatcher) -> Bool {
        if a == b { return true }

        switch (a, b) {
        case (.stringOp(let fA, let opA, let vA, _), .stringOp(let fB, let opB, let vB, _)):
            guard fA == fB else { return false }
            return stringOpSubsumes(opA: opA, valA: vA.lowercased(), opB: opB, valB: vB.lowercased(), isDomain: false)

        case (.stringOp(let fA, let opA, let vA, _), .stringIn(let fB, let valsB, _)):
            guard fA == fB, !valsB.isEmpty else { return false }
            return valsB.allSatisfy {
                stringOpSubsumes(opA: opA, valA: vA.lowercased(), opB: .equals, valB: $0.lowercased(), isDomain: false)
            }

        case (.stringIn(let fA, let valsA, _), .stringOp(let fB, .equals, let vB, _)):
            guard fA == fB else { return false }
            return Set(valsA.map { $0.lowercased() }).contains(vB.lowercased())

        case (.stringIn(let fA, let valsA, _), .stringIn(let fB, let valsB, _)):
            guard fA == fB, !valsB.isEmpty else { return false }
            let setA = Set(valsA.map { $0.lowercased() })
            return valsB.allSatisfy { setA.contains($0.lowercased()) }

        case (.domainOp(let opA, let vA, _), .domainOp(let opB, let vB, _)):
            let sOpA = domainOpToStringOp(opA)
            let sOpB = domainOpToStringOp(opB)
            return stringOpSubsumes(opA: sOpA, valA: vA.lowercased(), opB: sOpB, valB: vB.lowercased(), isDomain: true)

        case (.domainOp(let opA, let vA, _), .domainIn(let valsB, _)):
            guard !valsB.isEmpty else { return false }
            let sOpA = domainOpToStringOp(opA)
            return valsB.allSatisfy {
                stringOpSubsumes(opA: sOpA, valA: vA.lowercased(), opB: .equals, valB: $0.lowercased(), isDomain: true)
            }

        case (.domainIn(let valsA, _), .domainOp(.equals, let vB, _)):
            return Set(valsA.map { $0.lowercased() }).contains(vB.lowercased())

        case (.domainIn(let valsA, _), .domainIn(let valsB, _)):
            guard !valsB.isEmpty else { return false }
            let setA = Set(valsA.map { $0.lowercased() })
            return valsB.allSatisfy { setA.contains($0.lowercased()) }

        case (.platformIn(let valsA), .platformEquals(let vB)):
            return valsA.contains(vB)

        case (.platformIn(let valsA), .platformIn(let valsB)):
            return !valsB.isEmpty && Set(valsB).isSubset(of: Set(valsA))

        case (.sourceIn(let valsA), .sourceEquals(let vB)):
            return valsA.contains(vB)

        case (.sourceIn(let valsA), .sourceIn(let valsB)):
            return !valsB.isEmpty && Set(valsB).isSubset(of: Set(valsA))

        default:
            return false
        }
    }

    private static func domainOpToStringOp(_ op: DomainMatchOp) -> StringMatchOp {
        switch op {
        case .equals: return .equals
        case .contains: return .contains
        case .prefix: return .prefix
        case .suffix: return .suffix
        }
    }

    private static func stringOpSubsumes(
        opA: StringMatchOp,
        valA: String,
        opB: StringMatchOp,
        valB: String,
        isDomain: Bool
    ) -> Bool {
        if opA == opB && valA == valB {
            return true
        }
        switch opA {
        case .equals, .regex:
            return false
        case .prefix:
            return (opB == .equals || opB == .prefix) && valB.hasPrefix(valA)
        case .suffix:
            if isDomain {
                return (opB == .equals || opB == .suffix) && (valB == valA || valB.hasSuffix(".\(valA)"))
            }
            return (opB == .equals || opB == .suffix) && valB.hasSuffix(valA)
        case .contains:
            return opB != .regex && valB.contains(valA)
        }
    }
}
