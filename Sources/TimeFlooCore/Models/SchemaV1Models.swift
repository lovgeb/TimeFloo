import Foundation

// MARK: - Enumerations

public enum Platform: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    case macos
    case ios
    case harmonyos
}

public enum ActivitySource: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    case native
    case shortcut
    case ocr
    case manual
    case biome
}

public enum ActivityKind: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    case appActivity = "app_activity"
    case taskActivity = "task_activity"
}

public enum BillingStatus: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    case undetermined
    case nonBillable = "non_billable"
    case billable
    case billed
    case paid

    /// Returns true when the status represents billable client work (unbilled, billed, or paid).
    public var isBillable: Bool {
        switch self {
        case .billable, .billed, .paid:
            return true
        case .undetermined, .nonBillable:
            return false
        }
    }
}

public enum ProjectPattern: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    case solid
    case diagonal
    case dots
    case horizontal
    case crosshatch
    case vertical
}

public enum ProjectAssignmentSource: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    case unassigned
    case rule
    case manual
    case imported
}

public enum OverlapPolicy: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    case overrideAuto = "override_auto"
    case parallelAdditive = "parallel_additive"
    case fillIdleOnly = "fill_idle_only"
}

public enum ReconciliationMode: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    case taskPrecedenceUnion = "task_precedence_union"
    case rawSum = "raw_sum"
}

public enum ReviewStatus: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    case unverified
    case needsReview = "needs_review"
    case verified
    case rejected
}

public enum ReplacementMode: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    case append
    case replaceByDay = "replace_by_day"
    case dryRun = "dry_run"
}

// MARK: - Normalized Core Entities (schema/v1/activity-session.schema.json)

public struct Device: Codable, Equatable, Hashable, Sendable {
    public var id: String
    public var globalID: String
    public var platform: Platform
    public var displayName: String
    public var lastSeenAt: String

    public init(
        id: String,
        globalID: String,
        platform: Platform,
        displayName: String,
        lastSeenAt: String
    ) {
        self.id = id
        self.globalID = globalID
        self.platform = platform
        self.displayName = displayName
        self.lastSeenAt = lastSeenAt
    }
}

public struct Application: Codable, Equatable, Hashable, Sendable {
    public var id: String
    public var platform: Platform
    public var identifier: String
    public var displayName: String
    public var categoryHint: String?

    public init(
        id: String,
        platform: Platform,
        identifier: String,
        displayName: String,
        categoryHint: String? = nil
    ) {
        self.id = id
        self.platform = platform
        self.identifier = identifier
        self.displayName = displayName
        self.categoryHint = categoryHint
    }
}

public struct Project: Codable, Equatable, Hashable, Sendable {
    public var id: String
    public var parentID: String?
    public var title: String
    public var color: String?
    public var icon: String?
    public var pattern: ProjectPattern?
    public var sortOrder: Int
    public var productivityScore: Int
    public var ruleSpec: RuleSpec?
    public var rulePriority: Int
    public var defaultBillingStatus: BillingStatus?
    public var hourlyRateMinor: Int?
    public var currencyCode: String?
    public var clientName: String?

    public init(
        id: String,
        parentID: String? = nil,
        title: String,
        color: String? = nil,
        icon: String? = nil,
        pattern: ProjectPattern? = nil,
        sortOrder: Int = 0,
        productivityScore: Int = 0,
        ruleSpec: RuleSpec? = nil,
        rulePriority: Int = 0,
        defaultBillingStatus: BillingStatus? = nil,
        hourlyRateMinor: Int? = nil,
        currencyCode: String? = nil,
        clientName: String? = nil
    ) {
        self.id = id
        self.parentID = parentID
        self.title = title
        self.color = color
        self.icon = icon
        self.pattern = pattern
        self.sortOrder = sortOrder
        self.productivityScore = productivityScore
        self.ruleSpec = ruleSpec
        self.rulePriority = rulePriority
        self.defaultBillingStatus = defaultBillingStatus
        self.hourlyRateMinor = hourlyRateMinor
        self.currencyCode = currencyCode
        self.clientName = clientName
    }
}

public struct Filter: Codable, Equatable, Hashable, Sendable {
    public var id: String
    public var parentID: String?
    public var title: String
    public var filterSpec: FilterSpec
    public var sortOrder: Int

    public init(
        id: String,
        parentID: String? = nil,
        title: String,
        filterSpec: FilterSpec,
        sortOrder: Int = 0
    ) {
        self.id = id
        self.parentID = parentID
        self.title = title
        self.filterSpec = filterSpec
        self.sortOrder = sortOrder
    }
}

public struct AppActivity: Codable, Equatable, Hashable, Sendable {
    public var kind: String
    public var id: String
    public var deviceID: String
    public var applicationID: String
    public var domain: String?
    public var title: String?
    public var path: String?
    public var projectID: String?
    public var projectAssignmentSource: ProjectAssignmentSource?
    public var isProjectLocked: Bool?
    public var ruleID: String?
    public var startAt: String
    public var endAt: String?
    public var source: ActivitySource
    public var billingStatus: BillingStatus?
    public var isDeleted: Bool

    public init(
        id: String,
        deviceID: String,
        applicationID: String,
        domain: String? = nil,
        title: String? = nil,
        path: String? = nil,
        projectID: String? = nil,
        projectAssignmentSource: ProjectAssignmentSource? = nil,
        isProjectLocked: Bool? = nil,
        ruleID: String? = nil,
        startAt: String,
        endAt: String? = nil,
        source: ActivitySource,
        billingStatus: BillingStatus? = nil,
        isDeleted: Bool = false
    ) {
        self.kind = "app_activity"
        self.id = id
        self.deviceID = deviceID
        self.applicationID = applicationID
        self.domain = domain
        self.title = title
        self.path = path
        self.projectID = projectID
        self.projectAssignmentSource = projectAssignmentSource
        self.isProjectLocked = isProjectLocked
        self.ruleID = ruleID
        self.startAt = startAt
        self.endAt = endAt
        self.source = source
        self.billingStatus = billingStatus
        self.isDeleted = isDeleted
    }

    private enum CodingKeys: String, CodingKey {
        case kind
        case id
        case deviceID
        case applicationID
        case domain
        case title
        case path
        case projectID
        case projectAssignmentSource
        case isProjectLocked
        case ruleID
        case startAt
        case endAt
        case source
        case billingStatus
        case isDeleted
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(kind, forKey: .kind)
        try container.encode(id, forKey: .id)
        try container.encode(deviceID, forKey: .deviceID)
        try container.encode(applicationID, forKey: .applicationID)
        try container.encodeIfPresent(domain, forKey: .domain)
        try container.encodeIfPresent(title, forKey: .title)
        try container.encodeIfPresent(path, forKey: .path)
        try container.encodeIfPresent(projectID, forKey: .projectID)
        try container.encodeIfPresent(projectAssignmentSource, forKey: .projectAssignmentSource)
        try container.encodeIfPresent(isProjectLocked, forKey: .isProjectLocked)
        try container.encodeIfPresent(ruleID, forKey: .ruleID)
        try container.encode(startAt, forKey: .startAt)
        // `endAt` is required in schema/v1/activity-session.schema.json with type ["string", "null"].
        try container.encode(endAt, forKey: .endAt)
        try container.encode(source, forKey: .source)
        try container.encodeIfPresent(billingStatus, forKey: .billingStatus)
        try container.encode(isDeleted, forKey: .isDeleted)
    }

    public func effectiveBillingStatus(project: Project?) -> BillingStatus? {
        BillingResolver.effectiveStatus(activityStatus: billingStatus, project: project)
    }
}

public struct TaskActivity: Codable, Equatable, Hashable, Sendable {
    public var kind: String
    public var id: String
    public var deviceID: String?
    public var projectID: String?
    public var title: String
    public var notes: String?
    public var startAt: String
    public var endAt: String?
    public var overlapPolicy: OverlapPolicy?
    public var source: ActivitySource
    public var billingStatus: BillingStatus?
    public var isDeleted: Bool

    public init(
        id: String,
        deviceID: String? = nil,
        projectID: String? = nil,
        title: String,
        notes: String? = nil,
        startAt: String,
        endAt: String? = nil,
        overlapPolicy: OverlapPolicy? = nil,
        source: ActivitySource,
        billingStatus: BillingStatus? = nil,
        isDeleted: Bool = false
    ) {
        self.kind = "task_activity"
        self.id = id
        self.deviceID = deviceID
        self.projectID = projectID
        self.title = title
        self.notes = notes
        self.startAt = startAt
        self.endAt = endAt
        self.overlapPolicy = overlapPolicy
        self.source = source
        self.billingStatus = billingStatus
        self.isDeleted = isDeleted
    }

    private enum CodingKeys: String, CodingKey {
        case kind
        case id
        case deviceID
        case projectID
        case title
        case notes
        case startAt
        case endAt
        case overlapPolicy
        case source
        case billingStatus
        case isDeleted
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(kind, forKey: .kind)
        try container.encode(id, forKey: .id)
        try container.encodeIfPresent(deviceID, forKey: .deviceID)
        try container.encodeIfPresent(projectID, forKey: .projectID)
        try container.encode(title, forKey: .title)
        try container.encodeIfPresent(notes, forKey: .notes)
        try container.encode(startAt, forKey: .startAt)
        // `endAt` is required in schema/v1/activity-session.schema.json with type ["string", "null"].
        try container.encode(endAt, forKey: .endAt)
        try container.encodeIfPresent(overlapPolicy, forKey: .overlapPolicy)
        try container.encode(source, forKey: .source)
        try container.encodeIfPresent(billingStatus, forKey: .billingStatus)
        try container.encode(isDeleted, forKey: .isDeleted)
    }

    public func effectiveBillingStatus(project: Project?) -> BillingStatus? {
        BillingResolver.effectiveStatus(activityStatus: billingStatus, project: project)
    }
}

public enum ActivitySession: Codable, Equatable, Hashable, Sendable {
    case app(AppActivity)
    case task(TaskActivity)

    private enum CodingKeys: String, CodingKey {
        case kind
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(String.self, forKey: .kind)
        switch kind {
        case "app_activity":
            self = .app(try AppActivity(from: decoder))
        case "task_activity":
            self = .task(try TaskActivity(from: decoder))
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .kind,
                in: container,
                debugDescription: "Unsupported activity kind '\(kind)'."
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        switch self {
        case .app(let activity):
            try activity.encode(to: encoder)
        case .task(let activity):
            try activity.encode(to: encoder)
        }
    }
}

// MARK: - Daily Usage Summary (schema/v1/daily-summary.schema.json)

public struct OCRMetadata: Codable, Equatable, Hashable, Sendable {
    public var confidence: Double?
    public var rawTextExcerpt: String?

    public init(confidence: Double? = nil, rawTextExcerpt: String? = nil) {
        self.confidence = confidence
        self.rawTextExcerpt = rawTextExcerpt
    }
}

public struct DailyEntry: Codable, Equatable, Hashable, Sendable {
    public var application: Application?
    public var domain: String?
    public var projectID: String?
    public var categoryHint: String?
    public var durationSeconds: Int
    public var sessionCount: Int?
    public var billingStatus: BillingStatus?
    public var billableDurationSeconds: Int?
    public var billableAmountMinor: Int?
    public var currencyCode: String?
    public var reviewStatus: ReviewStatus?
    public var ocrMetadata: OCRMetadata?

    public init(
        application: Application? = nil,
        domain: String? = nil,
        projectID: String? = nil,
        categoryHint: String? = nil,
        durationSeconds: Int,
        sessionCount: Int? = nil,
        billingStatus: BillingStatus? = nil,
        billableDurationSeconds: Int? = nil,
        billableAmountMinor: Int? = nil,
        currencyCode: String? = nil,
        reviewStatus: ReviewStatus? = nil,
        ocrMetadata: OCRMetadata? = nil
    ) {
        self.application = application
        self.domain = domain
        self.projectID = projectID
        self.categoryHint = categoryHint
        self.durationSeconds = durationSeconds
        self.sessionCount = sessionCount
        self.billingStatus = billingStatus
        self.billableDurationSeconds = billableDurationSeconds
        self.billableAmountMinor = billableAmountMinor
        self.currencyCode = currencyCode
        self.reviewStatus = reviewStatus
        self.ocrMetadata = ocrMetadata
    }
}

public struct DailyUsageSummary: Codable, Equatable, Hashable, Sendable {
    public var schemaVersion: String
    public var date: String
    public var timeZone: String
    public var device: Device
    public var source: ActivitySource
    public var reconciliationMode: ReconciliationMode?
    public var totalDurationSeconds: Int
    public var overlapAdjustedSeconds: Int?
    public var idleDurationSeconds: Int?
    public var reviewStatus: ReviewStatus?
    public var ocrMetadata: OCRMetadata?
    public var entries: [DailyEntry]

    public init(
        schemaVersion: String = "1.0",
        date: String,
        timeZone: String,
        device: Device,
        source: ActivitySource,
        reconciliationMode: ReconciliationMode? = nil,
        totalDurationSeconds: Int,
        overlapAdjustedSeconds: Int? = nil,
        idleDurationSeconds: Int? = nil,
        reviewStatus: ReviewStatus? = nil,
        ocrMetadata: OCRMetadata? = nil,
        entries: [DailyEntry]
    ) {
        self.schemaVersion = schemaVersion
        self.date = date
        self.timeZone = timeZone
        self.device = device
        self.source = source
        self.reconciliationMode = reconciliationMode
        self.totalDurationSeconds = totalDurationSeconds
        self.overlapAdjustedSeconds = overlapAdjustedSeconds
        self.idleDurationSeconds = idleDurationSeconds
        self.reviewStatus = reviewStatus
        self.ocrMetadata = ocrMetadata
        self.entries = entries
    }
}

// MARK: - Import Batch (schema/v1/import-batch.schema.json)

public struct ImportBatch: Codable, Equatable, Hashable, Sendable {
    public var schemaVersion: String
    public var id: String
    public var deviceID: String
    public var source: ActivitySource
    public var fileHash: String
    public var replacementMode: ReplacementMode?
    public var supersedesBatchID: String?
    public var importedAt: String
    public var recordCount: Int
    public var devices: [Device]
    public var applications: [Application]
    public var projects: [Project]
    public var filters: [Filter]
    public var activities: [ActivitySession]
    public var dailySummaries: [DailyUsageSummary]

    public init(
        schemaVersion: String = "1.0",
        id: String,
        deviceID: String,
        source: ActivitySource,
        fileHash: String,
        replacementMode: ReplacementMode? = nil,
        supersedesBatchID: String? = nil,
        importedAt: String,
        recordCount: Int,
        devices: [Device] = [],
        applications: [Application] = [],
        projects: [Project] = [],
        filters: [Filter] = [],
        activities: [ActivitySession] = [],
        dailySummaries: [DailyUsageSummary] = []
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.deviceID = deviceID
        self.source = source
        self.fileHash = fileHash
        self.replacementMode = replacementMode
        self.supersedesBatchID = supersedesBatchID
        self.importedAt = importedAt
        self.recordCount = recordCount
        self.devices = devices
        self.applications = applications
        self.projects = projects
        self.filters = filters
        self.activities = activities
        self.dailySummaries = dailySummaries
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case id
        case deviceID
        case source
        case fileHash
        case replacementMode
        case supersedesBatchID
        case importedAt
        case recordCount
        case devices
        case applications
        case projects
        case filters
        case activities
        case dailySummaries
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try container.decode(String.self, forKey: .schemaVersion)
        self.id = try container.decode(String.self, forKey: .id)
        self.deviceID = try container.decode(String.self, forKey: .deviceID)
        self.source = try container.decode(ActivitySource.self, forKey: .source)
        self.fileHash = try container.decode(String.self, forKey: .fileHash)
        self.replacementMode = try container.decodeIfPresent(ReplacementMode.self, forKey: .replacementMode)
        self.supersedesBatchID = try container.decodeIfPresent(String.self, forKey: .supersedesBatchID)
        self.importedAt = try container.decode(String.self, forKey: .importedAt)
        self.recordCount = try container.decode(Int.self, forKey: .recordCount)
        self.devices = try container.decodeIfPresent([Device].self, forKey: .devices) ?? []
        self.applications = try container.decodeIfPresent([Application].self, forKey: .applications) ?? []
        self.projects = try container.decodeIfPresent([Project].self, forKey: .projects) ?? []
        self.filters = try container.decodeIfPresent([Filter].self, forKey: .filters) ?? []
        self.activities = try container.decodeIfPresent([ActivitySession].self, forKey: .activities) ?? []
        self.dailySummaries = try container.decodeIfPresent([DailyUsageSummary].self, forKey: .dailySummaries) ?? []
    }
}
