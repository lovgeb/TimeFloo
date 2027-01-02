import Foundation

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
    case externalExport = "external_export"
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

public struct OCRMetadata: Codable, Equatable, Hashable, Sendable {
    public let confidence: Double?
    public let rawTextExcerpt: String?

    public init(confidence: Double? = nil, rawTextExcerpt: String? = nil) {
        self.confidence = confidence
        self.rawTextExcerpt = rawTextExcerpt
    }
}

public struct Device: Codable, Equatable, Hashable, Sendable {
    public let id: String
    public let globalID: String
    public let platform: Platform
    public let displayName: String
    public let lastSeenAt: String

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
    public let id: String
    public let platform: Platform
    public let identifier: String
    public let displayName: String
    public let categoryHint: String?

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
    public let id: String
    public let parentID: String?
    public let title: String
    public let color: String?
    public let icon: String?
    public let pattern: ProjectPattern?
    public let sortOrder: Int
    public let productivityScore: Int
    public let ruleSpec: RuleSpec?
    public let rulePriority: Int
    public let defaultBillingStatus: BillingStatus?
    public let hourlyRateMinor: Int?
    public let currencyCode: String?
    public let clientName: String?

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
    public let id: String
    public let parentID: String?
    public let title: String
    public let filterSpec: FilterSpec
    public let sortOrder: Int

    public init(
        id: String,
        parentID: String? = nil,
        title: String,
        filterSpec: FilterSpec,
        sortOrder: Int
    ) {
        self.id = id
        self.parentID = parentID
        self.title = title
        self.filterSpec = filterSpec
        self.sortOrder = sortOrder
    }
}

public struct AppActivity: Codable, Equatable, Hashable, Sendable {
    public let kind: String
    public let id: String
    public let deviceID: String
    public let applicationID: String
    public let domain: String?
    public let title: String?
    public let path: String?
    public let projectID: String?
    public let projectAssignmentSource: ProjectAssignmentSource
    public let isProjectLocked: Bool
    public let ruleID: String?
    public let startAt: String
    public let endAt: String?
    public let source: ActivitySource
    public let billingStatus: BillingStatus?
    public let isDeleted: Bool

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

    public init(
        id: String,
        deviceID: String,
        applicationID: String,
        domain: String? = nil,
        title: String? = nil,
        path: String? = nil,
        projectID: String? = nil,
        projectAssignmentSource: ProjectAssignmentSource = .unassigned,
        isProjectLocked: Bool = false,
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

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.kind = try container.decode(String.self, forKey: .kind)
        self.id = try container.decode(String.self, forKey: .id)
        self.deviceID = try container.decode(String.self, forKey: .deviceID)
        self.applicationID = try container.decode(String.self, forKey: .applicationID)
        self.domain = try container.decodeIfPresent(String.self, forKey: .domain)
        self.title = try container.decodeIfPresent(String.self, forKey: .title)
        self.path = try container.decodeIfPresent(String.self, forKey: .path)
        self.projectID = try container.decodeIfPresent(String.self, forKey: .projectID)
        self.projectAssignmentSource = try container.decodeIfPresent(ProjectAssignmentSource.self, forKey: .projectAssignmentSource) ?? .unassigned
        self.isProjectLocked = try container.decodeIfPresent(Bool.self, forKey: .isProjectLocked) ?? false
        self.ruleID = try container.decodeIfPresent(String.self, forKey: .ruleID)
        self.startAt = try container.decode(String.self, forKey: .startAt)
        self.endAt = try container.decodeIfPresent(String.self, forKey: .endAt)
        self.source = try container.decode(ActivitySource.self, forKey: .source)
        self.billingStatus = try container.decodeIfPresent(BillingStatus.self, forKey: .billingStatus)
        self.isDeleted = try container.decode(Bool.self, forKey: .isDeleted)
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
        try container.encode(projectAssignmentSource, forKey: .projectAssignmentSource)
        try container.encode(isProjectLocked, forKey: .isProjectLocked)
        try container.encodeIfPresent(ruleID, forKey: .ruleID)
        try container.encode(startAt, forKey: .startAt)
        // endAt is a required property in activity-session.schema.json with type ["string", "null"]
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
    public let kind: String
    public let id: String
    public let deviceID: String?
    public let projectID: String?
    public let title: String
    public let notes: String?
    public let startAt: String
    public let endAt: String?
    public let overlapPolicy: OverlapPolicy
    public let source: ActivitySource
    public let billingStatus: BillingStatus?
    public let isDeleted: Bool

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

    public init(
        id: String,
        deviceID: String? = nil,
        projectID: String? = nil,
        title: String,
        notes: String? = nil,
        startAt: String,
        endAt: String? = nil,
        overlapPolicy: OverlapPolicy = .overrideAuto,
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

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.kind = try container.decode(String.self, forKey: .kind)
        self.id = try container.decode(String.self, forKey: .id)
        self.deviceID = try container.decodeIfPresent(String.self, forKey: .deviceID)
        self.projectID = try container.decodeIfPresent(String.self, forKey: .projectID)
        self.title = try container.decode(String.self, forKey: .title)
        self.notes = try container.decodeIfPresent(String.self, forKey: .notes)
        self.startAt = try container.decode(String.self, forKey: .startAt)
        self.endAt = try container.decodeIfPresent(String.self, forKey: .endAt)
        self.overlapPolicy = try container.decodeIfPresent(OverlapPolicy.self, forKey: .overlapPolicy) ?? .overrideAuto
        self.source = try container.decode(ActivitySource.self, forKey: .source)
        self.billingStatus = try container.decodeIfPresent(BillingStatus.self, forKey: .billingStatus)
        self.isDeleted = try container.decode(Bool.self, forKey: .isDeleted)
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
        // endAt is a required property in activity-session.schema.json with type ["string", "null"]
        try container.encode(endAt, forKey: .endAt)
        try container.encode(overlapPolicy, forKey: .overlapPolicy)
        try container.encode(source, forKey: .source)
        try container.encodeIfPresent(billingStatus, forKey: .billingStatus)
        try container.encode(isDeleted, forKey: .isDeleted)
    }

    public func effectiveBillingStatus(project: Project?) -> BillingStatus? {
        BillingResolver.effectiveStatus(activityStatus: billingStatus, project: project)
    }
}

public typealias ActivitySession = ActivityRecord

public enum ActivityRecord: Codable, Equatable, Hashable, Sendable {
    case app(AppActivity)
    case task(TaskActivity)

    private enum KindKeys: String, CodingKey {
        case kind
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: KindKeys.self)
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

public struct DailyEntry: Codable, Equatable, Hashable, Sendable {
    public let application: Application?
    public let domain: String?
    public let projectID: String?
    public let categoryHint: String?
    public let durationSeconds: Int
    public let sessionCount: Int?
    public let billingStatus: BillingStatus?
    public let billableDurationSeconds: Int?
    public let billableAmountMinor: Int?
    public let currencyCode: String?
    public let reviewStatus: ReviewStatus
    public let ocrMetadata: OCRMetadata?

    private enum CodingKeys: String, CodingKey {
        case application
        case domain
        case projectID
        case categoryHint
        case durationSeconds
        case sessionCount
        case billingStatus
        case billableDurationSeconds
        case billableAmountMinor
        case currencyCode
        case reviewStatus
        case ocrMetadata
    }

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
        reviewStatus: ReviewStatus = .unverified,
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

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.application = try container.decodeIfPresent(Application.self, forKey: .application)
        self.domain = try container.decodeIfPresent(String.self, forKey: .domain)
        self.projectID = try container.decodeIfPresent(String.self, forKey: .projectID)
        self.categoryHint = try container.decodeIfPresent(String.self, forKey: .categoryHint)
        self.durationSeconds = try container.decode(Int.self, forKey: .durationSeconds)
        self.sessionCount = try container.decodeIfPresent(Int.self, forKey: .sessionCount)
        self.billingStatus = try container.decodeIfPresent(BillingStatus.self, forKey: .billingStatus)
        self.billableDurationSeconds = try container.decodeIfPresent(Int.self, forKey: .billableDurationSeconds)
        self.billableAmountMinor = try container.decodeIfPresent(Int.self, forKey: .billableAmountMinor)
        self.currencyCode = try container.decodeIfPresent(String.self, forKey: .currencyCode)
        self.reviewStatus = try container.decodeIfPresent(ReviewStatus.self, forKey: .reviewStatus) ?? .unverified
        self.ocrMetadata = try container.decodeIfPresent(OCRMetadata.self, forKey: .ocrMetadata)
    }
}

public struct DailyUsageSummary: Codable, Equatable, Hashable, Sendable {
    public let schemaVersion: String
    public let date: String
    public let timeZone: String
    public let device: Device
    public let source: ActivitySource
    public let reconciliationMode: ReconciliationMode
    public let totalDurationSeconds: Int
    public let overlapAdjustedSeconds: Int?
    public let idleDurationSeconds: Int?
    public let reviewStatus: ReviewStatus
    public let ocrMetadata: OCRMetadata?
    public let entries: [DailyEntry]

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case date
        case timeZone
        case device
        case source
        case reconciliationMode
        case totalDurationSeconds
        case overlapAdjustedSeconds
        case idleDurationSeconds
        case reviewStatus
        case ocrMetadata
        case entries
    }

    public init(
        schemaVersion: String = "1.0",
        date: String,
        timeZone: String,
        device: Device,
        source: ActivitySource,
        reconciliationMode: ReconciliationMode = .taskPrecedenceUnion,
        totalDurationSeconds: Int,
        overlapAdjustedSeconds: Int? = nil,
        idleDurationSeconds: Int? = nil,
        reviewStatus: ReviewStatus = .unverified,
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

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try container.decode(String.self, forKey: .schemaVersion)
        self.date = try container.decode(String.self, forKey: .date)
        self.timeZone = try container.decode(String.self, forKey: .timeZone)
        self.device = try container.decode(Device.self, forKey: .device)
        self.source = try container.decode(ActivitySource.self, forKey: .source)
        self.reconciliationMode = try container.decodeIfPresent(ReconciliationMode.self, forKey: .reconciliationMode) ?? .taskPrecedenceUnion
        self.totalDurationSeconds = try container.decode(Int.self, forKey: .totalDurationSeconds)
        self.overlapAdjustedSeconds = try container.decodeIfPresent(Int.self, forKey: .overlapAdjustedSeconds)
        self.idleDurationSeconds = try container.decodeIfPresent(Int.self, forKey: .idleDurationSeconds)
        self.reviewStatus = try container.decodeIfPresent(ReviewStatus.self, forKey: .reviewStatus) ?? .unverified
        self.ocrMetadata = try container.decodeIfPresent(OCRMetadata.self, forKey: .ocrMetadata)
        self.entries = try container.decode([DailyEntry].self, forKey: .entries)
    }
}

public struct ImportBatch: Codable, Equatable, Hashable, Sendable {
    public let schemaVersion: String
    public let id: String
    public let deviceID: String
    public let source: ActivitySource
    public let originTool: String?
    public let fileHash: String
    public let replacementMode: ReplacementMode
    public let supersedesBatchID: String?
    public let importedAt: String
    public let recordCount: Int
    public let devices: [Device]
    public let applications: [Application]
    public let projects: [Project]
    public let filters: [Filter]
    public let activities: [ActivityRecord]
    public let dailySummaries: [DailyUsageSummary]

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case id
        case deviceID
        case source
        case originTool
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

    public init(
        schemaVersion: String = "1.0",
        id: String,
        deviceID: String,
        source: ActivitySource,
        originTool: String? = nil,
        fileHash: String,
        replacementMode: ReplacementMode = .append,
        supersedesBatchID: String? = nil,
        importedAt: String,
        recordCount: Int? = nil,
        devices: [Device] = [],
        applications: [Application] = [],
        projects: [Project] = [],
        filters: [Filter] = [],
        activities: [ActivityRecord] = [],
        dailySummaries: [DailyUsageSummary] = []
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.deviceID = deviceID
        self.source = source
        self.originTool = originTool
        self.fileHash = fileHash
        self.replacementMode = replacementMode
        self.supersedesBatchID = supersedesBatchID
        self.importedAt = importedAt
        self.recordCount = recordCount ?? (activities.count + dailySummaries.count)
        self.devices = devices
        self.applications = applications
        self.projects = projects
        self.filters = filters
        self.activities = activities
        self.dailySummaries = dailySummaries
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try container.decode(String.self, forKey: .schemaVersion)
        self.id = try container.decode(String.self, forKey: .id)
        self.deviceID = try container.decode(String.self, forKey: .deviceID)
        self.source = try container.decode(ActivitySource.self, forKey: .source)
        self.originTool = try container.decodeIfPresent(String.self, forKey: .originTool)
        self.fileHash = try container.decode(String.self, forKey: .fileHash)
        self.replacementMode = try container.decodeIfPresent(ReplacementMode.self, forKey: .replacementMode) ?? .append
        self.supersedesBatchID = try container.decodeIfPresent(String.self, forKey: .supersedesBatchID)
        self.importedAt = try container.decode(String.self, forKey: .importedAt)
        self.recordCount = try container.decode(Int.self, forKey: .recordCount)
        self.devices = try container.decodeIfPresent([Device].self, forKey: .devices) ?? []
        self.applications = try container.decodeIfPresent([Application].self, forKey: .applications) ?? []
        self.projects = try container.decodeIfPresent([Project].self, forKey: .projects) ?? []
        self.filters = try container.decodeIfPresent([Filter].self, forKey: .filters) ?? []
        self.activities = try container.decodeIfPresent([ActivityRecord].self, forKey: .activities) ?? []
        self.dailySummaries = try container.decodeIfPresent([DailyUsageSummary].self, forKey: .dailySummaries) ?? []
    }
}
