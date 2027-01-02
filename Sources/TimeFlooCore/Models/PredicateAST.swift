import Foundation

// MARK: - Supporting AST Enums (schema/v1/predicate-ast.schema.json)

public enum RuleStringField: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    case applicationIdentifier
    case title
    case path
}

public enum StringMatchOp: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    case equals
    case contains
    case prefix
    case suffix
    case regex
}

public enum DomainMatchOp: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    case equals
    case contains
    case prefix
    case suffix
}

public enum RuleNullableField: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    case applicationIdentifier
    case domain
    case title
    case path
}

public enum FilterEntityIDField: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    case projectID
    case deviceID
}

public enum ActivityKind: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    case appActivity = "app_activity"
    case taskActivity = "task_activity"
}

public enum ComparisonOp: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    case equals
    case gt
    case gte
    case lt
    case lte
}

public enum RelativeDatePreset: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    case today
    case yesterday
    case thisWeek = "this_week"
    case lastWeek = "last_week"
    case thisMonth = "this_month"
    case lastMonth = "last_month"
    case thisYear = "this_year"
    case last7Days = "last_7_days"
    case last30Days = "last_30_days"
    case last90Days = "last_90_days"
}

public enum RelativeDateUnit: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    case hours
    case days
    case weeks
    case months
}

// MARK: - RuleSpec & RuleNode

public struct RuleSpec: Codable, Equatable, Hashable, Sendable {
    public static let currentSchemaVersion = "1.0"
    public static let maxNestingDepth = 16

    public let schemaVersion: String
    public let predicate: RuleNode

    public init(schemaVersion: String = RuleSpec.currentSchemaVersion, predicate: RuleNode) {
        self.schemaVersion = schemaVersion
        self.predicate = predicate
    }

    public func maxDepth() -> Int {
        predicate.maxDepth()
    }

    public func toCanonicalJSONString() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(self)
        return String(decoding: data, as: UTF8.self)
    }

    public static func fromJSONString(_ json: String) throws -> RuleSpec {
        try JSONDecoder().decode(RuleSpec.self, from: Data(json.utf8))
    }
}

public indirect enum RuleNode: Codable, Equatable, Hashable, Sendable {
    case all([RuleNode])
    case any([RuleNode])
    case not(RuleNode)
    case matcher(RuleMatcher)

    private enum CodingKeys: String, CodingKey {
        case all
        case any
        case not
    }

    public func maxDepth() -> Int {
        switch self {
        case .matcher:
            return 1
        case .not(let child):
            return 1 + child.maxDepth()
        case .all(let children), .any(let children):
            return 1 + (children.map { $0.maxDepth() }.max() ?? 0)
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let hasAll = container.contains(.all)
        let hasAny = container.contains(.any)
        let hasNot = container.contains(.not)

        let branchCount = (hasAll ? 1 : 0) + (hasAny ? 1 : 0) + (hasNot ? 1 : 0)
        if branchCount > 1 {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "RuleNode cannot contain multiple boolean combinators ('all', 'any', 'not')."
                )
            )
        }

        if hasAll {
            self = .all(try container.decode([RuleNode].self, forKey: .all))
        } else if hasAny {
            self = .any(try container.decode([RuleNode].self, forKey: .any))
        } else if hasNot {
            self = .not(try container.decode(RuleNode.self, forKey: .not))
        } else {
            self = .matcher(try RuleMatcher(from: decoder))
        }
    }

    public func encode(to encoder: Encoder) throws {
        switch self {
        case .all(let nodes):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(nodes, forKey: .all)
        case .any(let nodes):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(nodes, forKey: .any)
        case .not(let node):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(node, forKey: .not)
        case .matcher(let matcher):
            try matcher.encode(to: encoder)
        }
    }
}

public enum RuleMatcher: Codable, Equatable, Hashable, Sendable {
    case stringOp(field: RuleStringField, op: StringMatchOp, value: String, caseSensitive: Bool? = nil)
    case stringIn(field: RuleStringField, value: [String], caseSensitive: Bool? = nil)
    case domainOp(op: DomainMatchOp, value: String, caseSensitive: Bool? = nil)
    case domainRegex(value: String, caseSensitive: Bool? = nil)
    case domainIn(value: [String], caseSensitive: Bool? = nil)
    case isNull(field: RuleNullableField, value: Bool)
    case platformEquals(Platform)
    case platformIn([Platform])
    case sourceEquals(ActivitySource)
    case sourceIn([ActivitySource])

    private enum CodingKeys: String, CodingKey {
        case field
        case op
        case value
        case caseSensitive
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let field = try container.decode(String.self, forKey: .field)
        let op = try container.decode(String.self, forKey: .op)

        switch field {
        case "applicationIdentifier", "title", "path":
            guard let stringField = RuleStringField(rawValue: field) else {
                throw DecodingError.dataCorruptedError(forKey: .field, in: container, debugDescription: "Invalid string field '\(field)'.")
            }
            if op == "isNull" {
                let nullableField = RuleNullableField(rawValue: field)!
                let boolVal = try container.decode(Bool.self, forKey: .value)
                self = .isNull(field: nullableField, value: boolVal)
            } else if op == "in" {
                let values = try container.decode([String].self, forKey: .value)
                let caseSensitive = try container.decodeIfPresent(Bool.self, forKey: .caseSensitive)
                self = .stringIn(field: stringField, value: values, caseSensitive: caseSensitive)
            } else if let matchOp = StringMatchOp(rawValue: op) {
                let value = try container.decode(String.self, forKey: .value)
                let caseSensitive = try container.decodeIfPresent(Bool.self, forKey: .caseSensitive)
                self = .stringOp(field: stringField, op: matchOp, value: value, caseSensitive: caseSensitive)
            } else {
                throw DecodingError.dataCorruptedError(forKey: .op, in: container, debugDescription: "Unsupported operator '\(op)' for field '\(field)'.")
            }

        case "domain":
            if op == "isNull" {
                let boolVal = try container.decode(Bool.self, forKey: .value)
                self = .isNull(field: .domain, value: boolVal)
            } else if op == "in" {
                let values = try container.decode([String].self, forKey: .value)
                let caseSensitive = try container.decodeIfPresent(Bool.self, forKey: .caseSensitive)
                self = .domainIn(value: values, caseSensitive: caseSensitive)
            } else if op == "regex" {
                let value = try container.decode(String.self, forKey: .value)
                let caseSensitive = try container.decodeIfPresent(Bool.self, forKey: .caseSensitive)
                self = .domainRegex(value: value, caseSensitive: caseSensitive)
            } else if let domainOp = DomainMatchOp(rawValue: op) {
                let value = try container.decode(String.self, forKey: .value)
                let caseSensitive = try container.decodeIfPresent(Bool.self, forKey: .caseSensitive)
                self = .domainOp(op: domainOp, value: value, caseSensitive: caseSensitive)
            } else {
                throw DecodingError.dataCorruptedError(forKey: .op, in: container, debugDescription: "Unsupported operator '\(op)' for field 'domain'.")
            }

        case "platform":
            if op == "equals" {
                let value = try container.decode(Platform.self, forKey: .value)
                self = .platformEquals(value)
            } else if op == "in" {
                let values = try container.decode([Platform].self, forKey: .value)
                self = .platformIn(values)
            } else {
                throw DecodingError.dataCorruptedError(forKey: .op, in: container, debugDescription: "Unsupported operator '\(op)' for field 'platform'.")
            }

        case "source":
            if op == "equals" {
                let value = try container.decode(ActivitySource.self, forKey: .value)
                self = .sourceEquals(value)
            } else if op == "in" {
                let values = try container.decode([ActivitySource].self, forKey: .value)
                self = .sourceIn(values)
            } else {
                throw DecodingError.dataCorruptedError(forKey: .op, in: container, debugDescription: "Unsupported operator '\(op)' for field 'source'.")
            }

        default:
            throw DecodingError.dataCorruptedError(forKey: .field, in: container, debugDescription: "Unsupported RuleMatcher field '\(field)'.")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .stringOp(let field, let op, let value, let caseSensitive):
            try container.encode(field.rawValue, forKey: .field)
            try container.encode(op.rawValue, forKey: .op)
            try container.encode(value, forKey: .value)
            try container.encodeIfPresent(caseSensitive, forKey: .caseSensitive)
        case .stringIn(let field, let value, let caseSensitive):
            try container.encode(field.rawValue, forKey: .field)
            try container.encode("in", forKey: .op)
            try container.encode(value, forKey: .value)
            try container.encodeIfPresent(caseSensitive, forKey: .caseSensitive)
        case .domainOp(let op, let value, let caseSensitive):
            try container.encode("domain", forKey: .field)
            try container.encode(op.rawValue, forKey: .op)
            try container.encode(value, forKey: .value)
            try container.encodeIfPresent(caseSensitive, forKey: .caseSensitive)
        case .domainRegex(let value, let caseSensitive):
            try container.encode("domain", forKey: .field)
            try container.encode("regex", forKey: .op)
            try container.encode(value, forKey: .value)
            try container.encodeIfPresent(caseSensitive, forKey: .caseSensitive)
        case .domainIn(let value, let caseSensitive):
            try container.encode("domain", forKey: .field)
            try container.encode("in", forKey: .op)
            try container.encode(value, forKey: .value)
            try container.encodeIfPresent(caseSensitive, forKey: .caseSensitive)
        case .isNull(let field, let value):
            try container.encode(field.rawValue, forKey: .field)
            try container.encode("isNull", forKey: .op)
            try container.encode(value, forKey: .value)
        case .platformEquals(let value):
            try container.encode("platform", forKey: .field)
            try container.encode("equals", forKey: .op)
            try container.encode(value, forKey: .value)
        case .platformIn(let values):
            try container.encode("platform", forKey: .field)
            try container.encode("in", forKey: .op)
            try container.encode(values, forKey: .value)
        case .sourceEquals(let value):
            try container.encode("source", forKey: .field)
            try container.encode("equals", forKey: .op)
            try container.encode(value, forKey: .value)
        case .sourceIn(let values):
            try container.encode("source", forKey: .field)
            try container.encode("in", forKey: .op)
            try container.encode(values, forKey: .value)
        }
    }
}

// MARK: - FilterSpec & FilterNode

public struct FilterSpec: Codable, Equatable, Hashable, Sendable {
    public static let currentSchemaVersion = "1.0"
    public static let maxNestingDepth = 16

    public let schemaVersion: String
    public let predicate: FilterNode

    public init(schemaVersion: String = FilterSpec.currentSchemaVersion, predicate: FilterNode) {
        self.schemaVersion = schemaVersion
        self.predicate = predicate
    }

    public func maxDepth() -> Int {
        predicate.maxDepth()
    }

    public func toCanonicalJSONString() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(self)
        return String(decoding: data, as: UTF8.self)
    }

    public static func fromJSONString(_ json: String) throws -> FilterSpec {
        try JSONDecoder().decode(FilterSpec.self, from: Data(json.utf8))
    }
}

public indirect enum FilterNode: Codable, Equatable, Hashable, Sendable {
    case all([FilterNode])
    case any([FilterNode])
    case not(FilterNode)
    case matcher(FilterMatcher)

    private enum CodingKeys: String, CodingKey {
        case all
        case any
        case not
    }

    public func maxDepth() -> Int {
        switch self {
        case .matcher:
            return 1
        case .not(let child):
            return 1 + child.maxDepth()
        case .all(let children), .any(let children):
            return 1 + (children.map { $0.maxDepth() }.max() ?? 0)
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let hasAll = container.contains(.all)
        let hasAny = container.contains(.any)
        let hasNot = container.contains(.not)

        let branchCount = (hasAll ? 1 : 0) + (hasAny ? 1 : 0) + (hasNot ? 1 : 0)
        if branchCount > 1 {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "FilterNode cannot contain multiple boolean combinators ('all', 'any', 'not')."
                )
            )
        }

        if hasAll {
            self = .all(try container.decode([FilterNode].self, forKey: .all))
        } else if hasAny {
            self = .any(try container.decode([FilterNode].self, forKey: .any))
        } else if hasNot {
            self = .not(try container.decode(FilterNode.self, forKey: .not))
        } else {
            self = .matcher(try FilterMatcher(from: decoder))
        }
    }

    public func encode(to encoder: Encoder) throws {
        switch self {
        case .all(let nodes):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(nodes, forKey: .all)
        case .any(let nodes):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(nodes, forKey: .any)
        case .not(let node):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(node, forKey: .not)
        case .matcher(let matcher):
            try matcher.encode(to: encoder)
        }
    }
}

public enum FilterMatcher: Codable, Equatable, Hashable, Sendable {
    case rule(RuleMatcher)
    case entityIDEquals(field: FilterEntityIDField, value: String)
    case entityIDIn(field: FilterEntityIDField, value: [String])
    case entityIDIsNull(field: FilterEntityIDField, value: Bool)
    case activityKindEquals(ActivityKind)
    case activityKindIn([ActivityKind])
    case isDeleted(Bool)
    case minDurationSeconds(Int)
    case productivityScoreCompare(op: ComparisonOp, value: Int)
    case productivityScoreIn([Int])
    case absoluteDateRange(start: String, end: String, timeZone: String? = nil)
    case relativeDatePreset(preset: RelativeDatePreset, timeZone: String? = nil)
    case relativeDateWindow(amount: Int, unit: RelativeDateUnit, includeCurrent: Bool? = nil, timeZone: String? = nil)

    private enum CodingKeys: String, CodingKey {
        case field
        case op
        case value
        case start
        case end
        case preset
        case amount
        case unit
        case includeCurrent
        case timeZone
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let field = try container.decode(String.self, forKey: .field)
        let op = try container.decode(String.self, forKey: .op)

        switch field {
        case "applicationIdentifier", "domain", "title", "path", "platform", "source":
            self = .rule(try RuleMatcher(from: decoder))

        case "projectID", "deviceID":
            let idField = FilterEntityIDField(rawValue: field)!
            if op == "equals" {
                self = .entityIDEquals(field: idField, value: try container.decode(String.self, forKey: .value))
            } else if op == "in" {
                self = .entityIDIn(field: idField, value: try container.decode([String].self, forKey: .value))
            } else if op == "isNull" {
                self = .entityIDIsNull(field: idField, value: try container.decode(Bool.self, forKey: .value))
            } else {
                throw DecodingError.dataCorruptedError(forKey: .op, in: container, debugDescription: "Unsupported operator '\(op)' for field '\(field)'.")
            }

        case "activityKind":
            if op == "equals" {
                self = .activityKindEquals(try container.decode(ActivityKind.self, forKey: .value))
            } else if op == "in" {
                self = .activityKindIn(try container.decode([ActivityKind].self, forKey: .value))
            } else {
                throw DecodingError.dataCorruptedError(forKey: .op, in: container, debugDescription: "Unsupported operator '\(op)' for field 'activityKind'.")
            }

        case "isDeleted":
            guard op == "equals" else {
                throw DecodingError.dataCorruptedError(forKey: .op, in: container, debugDescription: "Unsupported operator '\(op)' for field 'isDeleted'.")
            }
            self = .isDeleted(try container.decode(Bool.self, forKey: .value))

        case "minDurationSeconds":
            guard op == "gte" else {
                throw DecodingError.dataCorruptedError(forKey: .op, in: container, debugDescription: "Unsupported operator '\(op)' for field 'minDurationSeconds'.")
            }
            self = .minDurationSeconds(try container.decode(Int.self, forKey: .value))

        case "productivityScore":
            if op == "in" {
                self = .productivityScoreIn(try container.decode([Int].self, forKey: .value))
            } else if let compOp = ComparisonOp(rawValue: op) {
                self = .productivityScoreCompare(op: compOp, value: try container.decode(Int.self, forKey: .value))
            } else {
                throw DecodingError.dataCorruptedError(forKey: .op, in: container, debugDescription: "Unsupported operator '\(op)' for field 'productivityScore'.")
            }

        case "dateRange":
            let timeZone = try container.decodeIfPresent(String.self, forKey: .timeZone)
            if op == "absolute" {
                let start = try container.decode(String.self, forKey: .start)
                let end = try container.decode(String.self, forKey: .end)
                self = .absoluteDateRange(start: start, end: end, timeZone: timeZone)
            } else if op == "relative" {
                if container.contains(.preset) {
                    let preset = try container.decode(RelativeDatePreset.self, forKey: .preset)
                    self = .relativeDatePreset(preset: preset, timeZone: timeZone)
                } else {
                    let amount = try container.decode(Int.self, forKey: .amount)
                    let unit = try container.decode(RelativeDateUnit.self, forKey: .unit)
                    let includeCurrent = try container.decodeIfPresent(Bool.self, forKey: .includeCurrent)
                    self = .relativeDateWindow(amount: amount, unit: unit, includeCurrent: includeCurrent, timeZone: timeZone)
                }
            } else {
                throw DecodingError.dataCorruptedError(forKey: .op, in: container, debugDescription: "Unsupported operator '\(op)' for field 'dateRange'.")
            }

        default:
            throw DecodingError.dataCorruptedError(forKey: .field, in: container, debugDescription: "Unsupported FilterMatcher field '\(field)'.")
        }
    }

    public func encode(to encoder: Encoder) throws {
        switch self {
        case .rule(let ruleMatcher):
            try ruleMatcher.encode(to: encoder)
        case .entityIDEquals(let field, let value):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(field.rawValue, forKey: .field)
            try container.encode("equals", forKey: .op)
            try container.encode(value, forKey: .value)
        case .entityIDIn(let field, let value):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(field.rawValue, forKey: .field)
            try container.encode("in", forKey: .op)
            try container.encode(value, forKey: .value)
        case .entityIDIsNull(let field, let value):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(field.rawValue, forKey: .field)
            try container.encode("isNull", forKey: .op)
            try container.encode(value, forKey: .value)
        case .activityKindEquals(let kind):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode("activityKind", forKey: .field)
            try container.encode("equals", forKey: .op)
            try container.encode(kind, forKey: .value)
        case .activityKindIn(let kinds):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode("activityKind", forKey: .field)
            try container.encode("in", forKey: .op)
            try container.encode(kinds, forKey: .value)
        case .isDeleted(let value):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode("isDeleted", forKey: .field)
            try container.encode("equals", forKey: .op)
            try container.encode(value, forKey: .value)
        case .minDurationSeconds(let value):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode("minDurationSeconds", forKey: .field)
            try container.encode("gte", forKey: .op)
            try container.encode(value, forKey: .value)
        case .productivityScoreCompare(let op, let value):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode("productivityScore", forKey: .field)
            try container.encode(op.rawValue, forKey: .op)
            try container.encode(value, forKey: .value)
        case .productivityScoreIn(let values):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode("productivityScore", forKey: .field)
            try container.encode("in", forKey: .op)
            try container.encode(values, forKey: .value)
        case .absoluteDateRange(let start, let end, let timeZone):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode("dateRange", forKey: .field)
            try container.encode("absolute", forKey: .op)
            try container.encode(start, forKey: .start)
            try container.encode(end, forKey: .end)
            try container.encodeIfPresent(timeZone, forKey: .timeZone)
        case .relativeDatePreset(let preset, let timeZone):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode("dateRange", forKey: .field)
            try container.encode("relative", forKey: .op)
            try container.encode(preset, forKey: .preset)
            try container.encodeIfPresent(timeZone, forKey: .timeZone)
        case .relativeDateWindow(let amount, let unit, let includeCurrent, let timeZone):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode("dateRange", forKey: .field)
            try container.encode("relative", forKey: .op)
            try container.encode(amount, forKey: .amount)
            try container.encode(unit, forKey: .unit)
            try container.encodeIfPresent(includeCurrent, forKey: .includeCurrent)
            try container.encodeIfPresent(timeZone, forKey: .timeZone)
        }
    }
}
