import Foundation

public enum TimingExportFormat: String, Codable, Equatable, Sendable {
    case json
    case csv
}

public enum TimingImportError: Error, LocalizedError, Equatable {
    case emptyInput
    case unsupportedFormat(String)
    case invalidJSON(String)
    case invalidCSV(String)
    case missingRequiredField(String)
    case invalidTimestamp(String)

    public var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "Timing export input is empty."
        case .unsupportedFormat(let ext):
            return "Unsupported Timing export format '\(ext)'. Only standard JSON and CSV exports are supported."
        case .invalidJSON(let detail):
            return "Invalid Timing JSON export: \(detail)"
        case .invalidCSV(let detail):
            return "Invalid Timing CSV export: \(detail)"
        case .missingRequiredField(let field):
            return "Timing export record is missing required field '\(field)'."
        case .invalidTimestamp(let value):
            return "Unable to parse timestamp '\(value)'."
        }
    }
}

public struct TimingImportReport: Codable, Equatable, Sendable {
    public let format: TimingExportFormat
    public let fileHash: String
    public let dryRun: Bool
    public let alreadyImported: Bool
    public let projectCount: Int
    public let newProjectCount: Int
    public let applicationCount: Int
    public let appActivityCount: Int
    public let taskActivityCount: Int
    public let sanitization: SanitizationStats
    public let projectHierarchyAdditions: [String]
    public let batch: ImportBatch

    public init(
        format: TimingExportFormat,
        fileHash: String,
        dryRun: Bool,
        alreadyImported: Bool,
        projectCount: Int,
        newProjectCount: Int,
        applicationCount: Int,
        appActivityCount: Int,
        taskActivityCount: Int,
        sanitization: SanitizationStats,
        projectHierarchyAdditions: [String],
        batch: ImportBatch
    ) {
        self.format = format
        self.fileHash = fileHash
        self.dryRun = dryRun
        self.alreadyImported = alreadyImported
        self.projectCount = projectCount
        self.newProjectCount = newProjectCount
        self.applicationCount = applicationCount
        self.appActivityCount = appActivityCount
        self.taskActivityCount = taskActivityCount
        self.sanitization = sanitization
        self.projectHierarchyAdditions = projectHierarchyAdditions
        self.batch = batch
    }
}

/// Clean-room importer for user-exported Timing JSON and CSV reports.
/// Never reads Timing internal SQLite databases, proprietary binary blobs, or `.sdef` files.
public enum TimingExportImporter {
    public static let originToolName = "timing"

    public static func detectFormat(filePath: String, data: Data) throws -> TimingExportFormat {
        let lower = filePath.lowercased()
        if lower.hasSuffix(".json") {
            return .json
        }
        if lower.hasSuffix(".csv") {
            return .csv
        }
        if let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) {
            if text.hasPrefix("{") || text.hasPrefix("[") {
                return .json
            }
            if text.contains(",") {
                return .csv
            }
        }
        let ext = (filePath as NSString).pathExtension
        throw TimingImportError.unsupportedFormat(ext.isEmpty ? "unknown" : ext)
    }

    public static func parse(
        data: Data,
        format: TimingExportFormat,
        deviceID: String = "local-macos",
        deviceDisplayName: String = "Migrated Mac",
        importedAt: String = iso8601Now(),
        privacyOptions: ImportPrivacyOptions = .default
    ) throws -> (batch: ImportBatch, sanitization: SanitizationStats) {
        guard !data.isEmpty else {
            throw TimingImportError.emptyInput
        }

        let fileHash = SHA256Hasher.hexDigest(of: data)
        let rawRecords: [RawTimingRow]
        switch format {
        case .json:
            rawRecords = try parseJSONRows(data)
        case .csv:
            rawRecords = try parseCSVRows(data)
        }

        var sanitization = SanitizationStats()
        var projectsByPath: [String: Project] = [:]
        var projectOrder: [String] = []
        var appsByIdentifier: [String: Application] = [:]
        var activities: [ActivityRecord] = []

        func ensureProjectHierarchy(_ components: [String], color: String?, productivityScore: Int?) -> String? {
            let cleaned = components
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            guard !cleaned.isEmpty else { return nil }

            var parentID: String?
            var currentPathParts: [String] = []
            for (index, title) in cleaned.enumerated() {
                currentPathParts.append(title)
                let pathKey = currentPathParts.joined(separator: " > ")
                let normalizedKey = pathKey.lowercased()
                if let existing = projectsByPath[normalizedKey] {
                    parentID = existing.id
                } else {
                    let isLeaf = (index == cleaned.count - 1)
                    let projID = "proj-\(SHA256Hasher.hexDigest(of: normalizedKey).prefix(12))"
                    let validColor = isLeaf ? sanitizeHexColor(color) : nil
                    let score = isLeaf ? clampProductivityScore(productivityScore ?? 0) : 0
                    let project = Project(
                        id: projID,
                        parentID: parentID,
                        title: title,
                        color: validColor,
                        icon: nil,
                        pattern: nil,
                        sortOrder: projectOrder.count,
                        productivityScore: score,
                        ruleSpec: nil,
                        rulePriority: 100
                    )
                    projectsByPath[normalizedKey] = project
                    projectOrder.append(normalizedKey)
                    parentID = projID
                }
            }
            return parentID
        }

        func ensureApplication(displayName: String, bundleIdentifier: String?) -> String {
            let trimmedName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
            let identifier: String
            if let bundleIdentifier, !bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                identifier = bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                identifier = "external.app.\(slugify(trimmedName))"
            }
            let normalizedID = identifier.lowercased()
            if let existing = appsByIdentifier[normalizedID] {
                return existing.id
            }
            let appID = "app-\(SHA256Hasher.hexDigest(of: normalizedID).prefix(12))"
            let app = Application(
                id: appID,
                platform: .macos,
                identifier: identifier,
                displayName: trimmedName.isEmpty ? identifier : trimmedName,
                categoryHint: nil
            )
            appsByIdentifier[normalizedID] = app
            return appID
        }

        for (index, row) in rawRecords.enumerated() {
            let (startISO, endISO) = try resolveTimestamps(row: row)
            let projectID = ensureProjectHierarchy(
                row.projectPath,
                color: row.projectColor,
                productivityScore: row.productivityScore
            )

            let recordKey = "\(fileHash):\(index):\(startISO):\(endISO):\(row.isTask ? "task" : "app")"
            let recordID = "\(row.isTask ? "task" : "act")-\(SHA256Hasher.hexDigest(of: recordKey).prefix(16))"

            if row.isTask {
                let taskTitle = [row.title, row.projectPath.last, row.applicationName]
                    .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .first { !$0.isEmpty } ?? "Imported Task"
                let notes = row.notes?.trimmingCharacters(in: .whitespacesAndNewlines)
                let task = TaskActivity(
                    id: recordID,
                    deviceID: deviceID,
                    projectID: projectID,
                    title: taskTitle,
                    notes: (notes?.isEmpty == false) ? notes : nil,
                    startAt: startISO,
                    endAt: endISO,
                    overlapPolicy: .overrideAuto,
                    source: .externalExport,
                    isDeleted: false
                )
                activities.append(.task(task))
            } else {
                let appName = row.applicationName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Unknown Application"
                let appID = ensureApplication(displayName: appName, bundleIdentifier: row.bundleIdentifier)
                let sanitized = ActivitySanitizer.sanitizeAppActivityFields(
                    rawURLOrDomain: row.urlOrDomain,
                    rawTitle: row.title,
                    rawPath: row.path,
                    options: privacyOptions,
                    stats: &sanitization
                )
                let activity = AppActivity(
                    id: recordID,
                    deviceID: deviceID,
                    applicationID: appID,
                    domain: sanitized.domain,
                    title: sanitized.title,
                    path: sanitized.path,
                    projectID: projectID,
                    projectAssignmentSource: projectID != nil ? .imported : .unassigned,
                    isProjectLocked: false,
                    ruleID: nil,
                    startAt: startISO,
                    endAt: endISO,
                    source: .externalExport,
                    isDeleted: false
                )
                activities.append(.app(activity))
            }
        }

        let orderedProjects = projectOrder.compactMap { projectsByPath[$0] }
        let orderedApps = appsByIdentifier.values.sorted { $0.id < $1.id }
        let device = Device(
            id: deviceID,
            globalID: "device-\(SHA256Hasher.hexDigest(of: deviceID).prefix(16))",
            platform: .macos,
            displayName: deviceDisplayName,
            lastSeenAt: importedAt
        )
        let batchID = "batch-\(SHA256Hasher.hexDigest(of: "\(deviceID):external_export:\(fileHash)").prefix(16))"

        let batch = ImportBatch(
            schemaVersion: "1.0",
            id: batchID,
            deviceID: deviceID,
            source: .externalExport,
            originTool: originToolName,
            fileHash: fileHash,
            replacementMode: .append,
            supersedesBatchID: nil,
            importedAt: importedAt,
            recordCount: activities.count,
            devices: [device],
            applications: orderedApps,
            projects: orderedProjects,
            filters: [],
            activities: activities,
            dailySummaries: []
        )

        return (batch, sanitization)
    }

    public static func runImport(
        data: Data,
        format: TimingExportFormat,
        store: SQLiteStore,
        deviceID: String = "local-macos",
        deviceDisplayName: String = "Migrated Mac",
        importedAt: String = iso8601Now(),
        privacyOptions: ImportPrivacyOptions = .default,
        dryRun: Bool
    ) throws -> TimingImportReport {
        let (batch, sanitization) = try parse(
            data: data,
            format: format,
            deviceID: deviceID,
            deviceDisplayName: deviceDisplayName,
            importedAt: importedAt,
            privacyOptions: privacyOptions
        )

        let existingProjects = try store.listProjects()
        let existingProjectIDs = Set(existingProjects.map(\.id))
        let combinedByID = Dictionary(
            (existingProjects + batch.projects).map { ($0.id, $0) },
            uniquingKeysWith: { existing, _ in existing }
        )
        let newProjects = batch.projects.filter { !existingProjectIDs.contains($0.id) }
        let hierarchyAdditions = newProjects.map { project -> String in
            var parts = [project.title]
            var currentParent = project.parentID
            var guardCount = 0
            while let pid = currentParent, let parent = combinedByID[pid], guardCount < 16 {
                parts.insert(parent.title, at: 0)
                currentParent = parent.parentID
                guardCount += 1
            }
            return parts.joined(separator: " > ")
        }

        let alreadyImported: Bool
        if dryRun {
            alreadyImported = try store.hasImportBatch(
                deviceID: batch.deviceID,
                source: batch.source,
                fileHash: batch.fileHash
            )
        } else {
            let commitResult = try store.commitImportBatch(batch)
            switch commitResult {
            case .committed:
                alreadyImported = false
            case .alreadyImported:
                alreadyImported = true
            }
        }

        let appCount = batch.activities.reduce(into: 0) { count, record in
            if case .app = record { count += 1 }
        }
        let taskCount = batch.activities.reduce(into: 0) { count, record in
            if case .task = record { count += 1 }
        }

        return TimingImportReport(
            format: format,
            fileHash: batch.fileHash,
            dryRun: dryRun,
            alreadyImported: alreadyImported,
            projectCount: batch.projects.count,
            newProjectCount: newProjects.count,
            applicationCount: batch.applications.count,
            appActivityCount: appCount,
            taskActivityCount: taskCount,
            sanitization: sanitization,
            projectHierarchyAdditions: hierarchyAdditions,
            batch: batch
        )
    }

    // MARK: - Internal Raw Parsing

    private struct RawTimingRow {
        let isTask: Bool
        let startDateRaw: String?
        let endDateRaw: String?
        let durationSeconds: Double?
        let projectPath: [String]
        let projectColor: String?
        let productivityScore: Int?
        let applicationName: String?
        let bundleIdentifier: String?
        let title: String?
        let path: String?
        let urlOrDomain: String?
        let notes: String?
    }

    private static func parseJSONRows(_ data: Data) throws -> [RawTimingRow] {
        let object: Any
        do {
            object = try JSONSerialization.jsonObject(with: data, options: [])
        } catch {
            throw TimingImportError.invalidJSON(error.localizedDescription)
        }

        let items: [[String: Any]]
        if let array = object as? [[String: Any]] {
            items = array
        } else if let dict = object as? [String: Any] {
            if let entries = dict["entries"] as? [[String: Any]] {
                items = entries
            } else if let activities = dict["activities"] as? [[String: Any]] {
                items = activities
            } else if let timeEntries = dict["timeEntries"] as? [[String: Any]] {
                items = timeEntries
            } else if let dataArr = dict["data"] as? [[String: Any]] {
                items = dataArr
            } else {
                throw TimingImportError.invalidJSON("Expected a JSON array or an object containing 'entries', 'activities', 'timeEntries', or 'data'.")
            }
        } else {
            throw TimingImportError.invalidJSON("Top-level JSON must be an array or object.")
        }

        return items.map { dict in
            let lowered = Dictionary(
                uniqueKeysWithValues: dict.map { ($0.key.lowercased(), $0.value) }
            )

            func str(_ keys: [String]) -> String? {
                for key in keys {
                    if let val = lowered[key] as? String {
                        let trimmed = val.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty { return trimmed }
                    }
                }
                return nil
            }

            let kindRaw = str(["type", "kind", "activitytype", "activity_type", "entrytype"])
            let appName = str(["application", "app", "appname", "applicationname"])
            let bundleID = str(["bundleidentifier", "bundleid", "applicationidentifier", "identifier"])
            let title = str(["title", "windowtitle", "activitytitle", "tasktitle", "name"])
            let path = str(["path", "documentpath", "filepath"])
            let urlOrDomain = str(["url", "domain", "website", "host"])
            let notes = str(["notes", "note", "description"])
            let projectColor = str(["projectcolor", "color"])
            let productivity = parseInt(lowered["productivityscore"] ?? lowered["productivity"])
            let duration = parseDurationSeconds(lowered["duration"] ?? lowered["durationseconds"])

            let projectPath = extractProjectPath(from: lowered["project"] ?? lowered["projectpath"] ?? lowered["project_path"])
            let isTask = classifyIsTask(kindRaw: kindRaw, appName: appName, bundleID: bundleID)

            return RawTimingRow(
                isTask: isTask,
                startDateRaw: str(["startdate", "startat", "start_date", "start_at", "start"]),
                endDateRaw: str(["enddate", "endat", "end_date", "end_at", "end"]),
                durationSeconds: duration,
                projectPath: projectPath,
                projectColor: projectColor,
                productivityScore: productivity,
                applicationName: appName,
                bundleIdentifier: bundleID,
                title: title,
                path: path,
                urlOrDomain: urlOrDomain,
                notes: notes
            )
        }
    }

    private static func parseCSVRows(_ data: Data) throws -> [RawTimingRow] {
        guard let text = String(data: data, encoding: .utf8) else {
            throw TimingImportError.invalidCSV("CSV file is not valid UTF-8.")
        }
        let dicts = CSVParser.parseDictionaries(text)
        guard !dicts.isEmpty else {
            throw TimingImportError.invalidCSV("CSV file contains no data rows.")
        }

        return dicts.map { rawDict in
            let lowered = Dictionary(
                uniqueKeysWithValues: rawDict.map { (normalizeHeader($0.key), $0.value) }
            )

            func str(_ keys: [String]) -> String? {
                for key in keys {
                    if let val = lowered[key] {
                        let trimmed = val.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty { return trimmed }
                    }
                }
                return nil
            }

            let kindRaw = str(["type", "kind", "activitytype", "entrytype"])
            let appName = str(["application", "app", "appname", "applicationname"])
            let bundleID = str(["bundleidentifier", "bundleid", "applicationidentifier", "identifier"])
            let title = str(["title", "windowtitle", "activitytitle", "tasktitle", "name"])
            let path = str(["path", "documentpath", "filepath"])
            let urlOrDomain = str(["url", "domain", "website", "host"])
            let notes = str(["notes", "note", "description"])
            let projectColor = str(["projectcolor", "color"])
            let productivity = str(["productivityscore", "productivity"]).flatMap { Int($0) }
            let duration = str(["duration", "durationseconds"]).flatMap { parseDurationString($0) }
            let projectRaw = str(["project", "projectpath", "projecttitle"])
            let projectPath = projectRaw.map(splitProjectPathString) ?? []
            let isTask = classifyIsTask(kindRaw: kindRaw, appName: appName, bundleID: bundleID)

            return RawTimingRow(
                isTask: isTask,
                startDateRaw: str(["startdate", "startat", "start", "starttime"]),
                endDateRaw: str(["enddate", "endat", "end", "endtime"]),
                durationSeconds: duration,
                projectPath: projectPath,
                projectColor: projectColor,
                productivityScore: productivity,
                applicationName: appName,
                bundleIdentifier: bundleID,
                title: title,
                path: path,
                urlOrDomain: urlOrDomain,
                notes: notes
            )
        }
    }

    private static func normalizeHeader(_ header: String) -> String {
        header
            .lowercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "_", with: "")
            .replacingOccurrences(of: "-", with: "")
    }

    private static func classifyIsTask(kindRaw: String?, appName: String?, bundleID: String?) -> Bool {
        if let kind = kindRaw?.lowercased() {
            if kind.contains("task") || kind.contains("manual") || kind == "time entry" || kind == "time_entry" {
                return true
            }
            if kind.contains("app") || kind.contains("auto") {
                return false
            }
        }
        return (appName == nil && bundleID == nil)
    }

    private static func extractProjectPath(from value: Any?) -> [String] {
        guard let value else { return [] }
        if let str = value as? String {
            return splitProjectPathString(str)
        }
        if let arr = value as? [String] {
            return arr.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }
        if let dict = value as? [String: Any] {
            var parts: [String] = []
            if let parent = dict["parent"] {
                parts.append(contentsOf: extractProjectPath(from: parent))
            }
            if let title = (dict["title"] as? String) ?? (dict["name"] as? String) {
                parts.append(contentsOf: splitProjectPathString(title))
            }
            return parts
        }
        return []
    }

    private static func splitProjectPathString(_ raw: String) -> [String] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        for separator in ["▸", " > ", ">", " :: ", " / ", "/"] {
            if trimmed.contains(separator) {
                return trimmed
                    .components(separatedBy: separator)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
            }
        }
        return [trimmed]
    }

    private static func resolveTimestamps(row: RawTimingRow) throws -> (String, String) {
        guard let startRaw = row.startDateRaw else {
            throw TimingImportError.missingRequiredField("startDate")
        }
        guard let startDate = parseDate(startRaw) else {
            throw TimingImportError.invalidTimestamp(startRaw)
        }

        let endDate: Date
        if let endRaw = row.endDateRaw {
            guard let parsedEnd = parseDate(endRaw) else {
                throw TimingImportError.invalidTimestamp(endRaw)
            }
            endDate = parsedEnd >= startDate ? parsedEnd : startDate
        } else if let duration = row.durationSeconds, duration >= 0 {
            endDate = startDate.addingTimeInterval(duration)
        } else {
            throw TimingImportError.missingRequiredField("endDate or duration")
        }

        return (formatISO8601(startDate), formatISO8601(endDate))
    }

    private static func parseDate(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)

        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = isoFrac.date(from: trimmed) { return date }

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        if let date = iso.date(from: trimmed) { return date }

        let patterns = [
            "yyyy-MM-dd HH:mm:ssXXXXX",
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd'T'HH:mm:ss",
            "yyyy/MM/dd HH:mm:ss",
        ]
        for pattern in patterns {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            formatter.dateFormat = pattern
            if let date = formatter.date(from: trimmed) {
                return date
            }
        }
        return nil
    }

    private static func formatISO8601(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    public static func iso8601Now() -> String {
        formatISO8601(Date())
    }

    private static func parseInt(_ value: Any?) -> Int? {
        if let i = value as? Int { return i }
        if let d = value as? Double { return Int(d.rounded()) }
        if let s = value as? String { return Int(s.trimmingCharacters(in: .whitespacesAndNewlines)) }
        return nil
    }

    private static func parseDurationSeconds(_ value: Any?) -> Double? {
        if let d = value as? Double { return d }
        if let i = value as? Int { return Double(i) }
        if let s = value as? String { return parseDurationString(s) }
        return nil
    }

    private static func parseDurationString(_ raw: String) -> Double? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let seconds = Double(trimmed) {
            return seconds
        }
        let parts = trimmed.split(separator: ":").compactMap { Double($0) }
        if parts.count == 3 {
            return parts[0] * 3600 + parts[1] * 60 + parts[2]
        }
        if parts.count == 2 {
            return parts[0] * 60 + parts[1]
        }
        return nil
    }

    private static func sanitizeHexColor(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate = trimmed.hasPrefix("#") ? trimmed : "#\(trimmed)"
        let hexChars = CharacterSet(charactersIn: "0123456789ABCDEFabcdef")
        guard candidate.count == 7,
              candidate.dropFirst().unicodeScalars.allSatisfy({ hexChars.contains($0) })
        else {
            return nil
        }
        return candidate.uppercased()
    }

    private static func clampProductivityScore(_ value: Int) -> Int {
        min(2, max(-2, value))
    }

    private static func slugify(_ raw: String) -> String {
        let lowered = raw.lowercased()
        let allowed = lowered.unicodeScalars.map { scalar -> Character in
            if CharacterSet.alphanumerics.contains(scalar) {
                return Character(scalar)
            }
            return "-"
        }
        let collapsed = String(allowed)
            .split(separator: "-", omittingEmptySubsequences: true)
            .joined(separator: "-")
        return collapsed.isEmpty ? "unknown" : collapsed
    }
}
