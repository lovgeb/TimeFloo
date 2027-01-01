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
    public let sortOrder: Int
    public let productivityScore: Int
    public let ruleSpecJSON: String?
    public let rulePriority: Int

    public init(
        id: String,
        parentID: String? = nil,
        title: String,
        color: String? = nil,
        sortOrder: Int,
        productivityScore: Int,
        ruleSpecJSON: String? = nil,
        rulePriority: Int
    ) {
        self.id = id
        self.parentID = parentID
        self.title = title
        self.color = color
        self.sortOrder = sortOrder
        self.productivityScore = productivityScore
        self.ruleSpecJSON = ruleSpecJSON
        self.rulePriority = rulePriority
    }
}

public struct Filter: Codable, Equatable, Hashable, Sendable {
    public let id: String
    public let parentID: String?
    public let title: String
    public let filterSpecJSON: String
    public let sortOrder: Int

    public init(
        id: String,
        parentID: String? = nil,
        title: String,
        filterSpecJSON: String,
        sortOrder: Int
    ) {
        self.id = id
        self.parentID = parentID
        self.title = title
        self.filterSpecJSON = filterSpecJSON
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
    public let startAt: String
    public let endAt: String
    public let source: ActivitySource
    public let isDeleted: Bool

    public init(
        id: String,
        deviceID: String,
        applicationID: String,
        domain: String? = nil,
        title: String? = nil,
        path: String? = nil,
        projectID: String? = nil,
        startAt: String,
        endAt: String,
        source: ActivitySource,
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
        self.startAt = startAt
        self.endAt = endAt
        self.source = source
        self.isDeleted = isDeleted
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
    public let endAt: String
    public let source: ActivitySource
    public let isDeleted: Bool

    public init(
        id: String,
        deviceID: String? = nil,
        projectID: String? = nil,
        title: String,
        notes: String? = nil,
        startAt: String,
        endAt: String,
        source: ActivitySource,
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
        self.source = source
        self.isDeleted = isDeleted
    }
}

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

    public init(
        application: Application? = nil,
        domain: String? = nil,
        projectID: String? = nil,
        categoryHint: String? = nil,
        durationSeconds: Int,
        sessionCount: Int? = nil
    ) {
        self.application = application
        self.domain = domain
        self.projectID = projectID
        self.categoryHint = categoryHint
        self.durationSeconds = durationSeconds
        self.sessionCount = sessionCount
    }
}

public struct DailyUsageSummary: Codable, Equatable, Hashable, Sendable {
    public let schemaVersion: String
    public let date: String
    public let timeZone: String
    public let device: Device
    public let source: ActivitySource
    public let totalDurationSeconds: Int
    public let idleDurationSeconds: Int?
    public let entries: [DailyEntry]

    public init(
        schemaVersion: String = "1.0",
        date: String,
        timeZone: String,
        device: Device,
        source: ActivitySource,
        totalDurationSeconds: Int,
        idleDurationSeconds: Int? = nil,
        entries: [DailyEntry]
    ) {
        self.schemaVersion = schemaVersion
        self.date = date
        self.timeZone = timeZone
        self.device = device
        self.source = source
        self.totalDurationSeconds = totalDurationSeconds
        self.idleDurationSeconds = idleDurationSeconds
        self.entries = entries
    }
}

public struct ImportBatch: Codable, Equatable, Hashable, Sendable {
    public let schemaVersion: String
    public let id: String
    public let deviceID: String
    public let source: ActivitySource
    public let originTool: String?
    public let fileHash: String
    public let importedAt: String
    public let recordCount: Int
    public let devices: [Device]
    public let applications: [Application]
    public let projects: [Project]
    public let filters: [Filter]
    public let activities: [ActivityRecord]
    public let dailySummaries: [DailyUsageSummary]

    public init(
        schemaVersion: String = "1.0",
        id: String,
        deviceID: String,
        source: ActivitySource,
        originTool: String? = nil,
        fileHash: String,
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
        self.importedAt = importedAt
        self.recordCount = recordCount ?? (activities.count + dailySummaries.count)
        self.devices = devices
        self.applications = applications
        self.projects = projects
        self.filters = filters
        self.activities = activities
        self.dailySummaries = dailySummaries
    }
}
