import Foundation
#if canImport(SQLite3)
import SQLite3
#else
import CSQLite
#endif

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public enum SQLiteStoreError: Error, LocalizedError, Equatable {
    case openFailed(String)
    case executionFailed(String)
    case prepareFailed(String)
    case stepFailed(String)
    case invalidPredicateAST(String)
    case invalidField(String)
    case openSessionInHistoricalImport(activityID: String)

    public var errorDescription: String? {
        switch self {
        case .openFailed(let msg): return "SQLite open failed: \(msg)"
        case .executionFailed(let msg): return "SQLite execution failed: \(msg)"
        case .prepareFailed(let msg): return "SQLite prepare failed: \(msg)"
        case .stepFailed(let msg): return "SQLite step failed: \(msg)"
        case .invalidPredicateAST(let msg): return "Invalid predicate AST JSON in SQLite store: \(msg)"
        case .invalidField(let msg): return "Invalid field: \(msg)"
        case .openSessionInHistoricalImport(let id):
            return "Historical ImportBatch contains open session '\(id)' with endAt: null, which is rejected per import-batch.schema.json."
        }
    }
}

public enum ImportCommitResult: Equatable, Sendable {
    case committed(batchID: String, insertedActivities: Int)
    case alreadyImported(fileHash: String)
}

public final class SQLiteStore {
    private var db: OpaquePointer?
    public let path: String

    public init(path: String) throws {
        self.path = path
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        let rc = sqlite3_open_v2(path, &handle, flags, nil)
        guard rc == SQLITE_OK, let handle else {
            let msg = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown error"
            if let handle { sqlite3_close(handle) }
            throw SQLiteStoreError.openFailed(msg)
        }
        self.db = handle
        try configurePragmas()
        try migrate()
    }

    deinit {
        if let db {
            sqlite3_close(db)
        }
    }

    private func configurePragmas() throws {
        try execute("PRAGMA foreign_keys = ON;")
        if path != ":memory:" {
            try execute("PRAGMA journal_mode = WAL;")
        }
    }

    public func journalMode() throws -> String {
        var stmt: OpaquePointer?
        try prepare("PRAGMA journal_mode;", statement: &stmt)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW, let text = sqlite3_column_text(stmt, 0) else {
            return ""
        }
        return String(cString: text).lowercased()
    }

    private func migrate() throws {
        let ddl = """
        CREATE TABLE IF NOT EXISTS devices (
            id TEXT PRIMARY KEY,
            global_id TEXT NOT NULL,
            platform TEXT NOT NULL,
            display_name TEXT NOT NULL,
            last_seen_at TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS applications (
            id TEXT PRIMARY KEY,
            platform TEXT NOT NULL,
            identifier TEXT NOT NULL,
            display_name TEXT NOT NULL,
            category_hint TEXT
        );

        CREATE TABLE IF NOT EXISTS projects (
            id TEXT PRIMARY KEY,
            parent_id TEXT REFERENCES projects(id) ON DELETE SET NULL,
            title TEXT NOT NULL,
            color TEXT,
            icon TEXT,
            pattern TEXT,
            sort_order INTEGER NOT NULL,
            productivity_score INTEGER NOT NULL,
            rule_spec_json TEXT,
            rule_priority INTEGER NOT NULL,
            default_billing_status TEXT,
            hourly_rate_minor INTEGER CHECK (hourly_rate_minor IS NULL OR hourly_rate_minor >= 0),
            currency_code TEXT,
            client_name TEXT
        );

        CREATE TABLE IF NOT EXISTS filters (
            id TEXT PRIMARY KEY,
            parent_id TEXT REFERENCES filters(id) ON DELETE SET NULL,
            title TEXT NOT NULL,
            filter_spec_json TEXT NOT NULL,
            sort_order INTEGER NOT NULL
        );

        CREATE TABLE IF NOT EXISTS app_activities (
            id TEXT PRIMARY KEY,
            device_id TEXT NOT NULL REFERENCES devices(id),
            application_id TEXT NOT NULL REFERENCES applications(id),
            domain TEXT,
            title TEXT,
            path TEXT,
            project_id TEXT REFERENCES projects(id) ON DELETE SET NULL,
            project_assignment_source TEXT NOT NULL DEFAULT 'unassigned',
            is_project_locked INTEGER NOT NULL DEFAULT 0,
            rule_id TEXT,
            start_at TEXT NOT NULL,
            end_at TEXT,
            source TEXT NOT NULL,
            billing_status TEXT,
            is_deleted INTEGER NOT NULL DEFAULT 0
        );

        CREATE TABLE IF NOT EXISTS task_activities (
            id TEXT PRIMARY KEY,
            device_id TEXT REFERENCES devices(id),
            project_id TEXT REFERENCES projects(id) ON DELETE SET NULL,
            title TEXT NOT NULL,
            notes TEXT,
            start_at TEXT NOT NULL,
            end_at TEXT,
            overlap_policy TEXT NOT NULL DEFAULT 'override_auto',
            source TEXT NOT NULL,
            billing_status TEXT,
            is_deleted INTEGER NOT NULL DEFAULT 0
        );

        CREATE TABLE IF NOT EXISTS import_batches (
            id TEXT PRIMARY KEY,
            schema_version TEXT NOT NULL,
            device_id TEXT NOT NULL,
            source TEXT NOT NULL,
            origin_tool TEXT,
            file_hash TEXT NOT NULL,
            replacement_mode TEXT NOT NULL DEFAULT 'append',
            supersedes_batch_id TEXT,
            imported_at TEXT NOT NULL,
            record_count INTEGER NOT NULL,
            UNIQUE(device_id, source, file_hash)
        );
        """
        try execute(ddl)
    }

    public func hasImportBatch(deviceID: String, source: ActivitySource, fileHash: String) throws -> Bool {
        var stmt: OpaquePointer?
        try prepare(
            "SELECT 1 FROM import_batches WHERE device_id = ? AND source = ? AND file_hash = ? LIMIT 1;",
            statement: &stmt
        )
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: deviceID)
        bindText(stmt, index: 2, value: source.rawValue)
        bindText(stmt, index: 3, value: fileHash.lowercased())
        return sqlite3_step(stmt) == SQLITE_ROW
    }

    public func commitImportBatch(_ batch: ImportBatch) throws -> ImportCommitResult {
        // Per schema/v1/import-batch.schema.json, historical batches must reject unexpected
        // endAt: null rows so partial exports do not leave orphaned open sessions/timers.
        for record in batch.activities {
            switch record {
            case .app(let appActivity):
                if appActivity.endAt == nil {
                    throw SQLiteStoreError.openSessionInHistoricalImport(activityID: appActivity.id)
                }
            case .task(let taskActivity):
                if taskActivity.endAt == nil {
                    throw SQLiteStoreError.openSessionInHistoricalImport(activityID: taskActivity.id)
                }
            }
        }

        let normalizedHash = batch.fileHash.lowercased()
        if try hasImportBatch(deviceID: batch.deviceID, source: batch.source, fileHash: normalizedHash) {
            return .alreadyImported(fileHash: normalizedHash)
        }

        try execute("BEGIN IMMEDIATE;")
        do {
            if try hasImportBatch(deviceID: batch.deviceID, source: batch.source, fileHash: normalizedHash) {
                try execute("ROLLBACK;")
                return .alreadyImported(fileHash: normalizedHash)
            }

            for device in batch.devices {
                try upsertDevice(device)
            }
            for app in batch.applications {
                try upsertApplication(app)
            }
            for project in sortProjectsTopologically(batch.projects) {
                try upsertProject(project)
            }
            for filter in sortFiltersTopologically(batch.filters) {
                try upsertFilter(filter)
            }

            var insertedActivities = 0
            for record in batch.activities {
                switch record {
                case .app(let appActivity):
                    try upsertAppActivity(appActivity)
                    insertedActivities += 1
                case .task(let taskActivity):
                    try upsertTaskActivity(taskActivity)
                    insertedActivities += 1
                }
            }

            try insertImportBatchMetadata(batch, normalizedHash: normalizedHash)
            try execute("COMMIT;")
            return .committed(batchID: batch.id, insertedActivities: insertedActivities)
        } catch {
            _ = try? execute("ROLLBACK;")
            throw error
        }
    }

    public func applyStarterPack(_ pack: StarterTemplatePack, dryRun: Bool) throws -> StarterPackApplyReport {
        let existingProjects = try listProjects()
        let existingProjectIDs = Set(existingProjects.map(\.id))
        let existingFilters = try listFilters()
        let existingFilterIDs = Set(existingFilters.map(\.id))

        let newProjects = pack.projects.filter { !existingProjectIDs.contains($0.id) }
        let newFilters = pack.filters.filter { !existingFilterIDs.contains($0.id) }

        let combinedProjects = existingProjects + newProjects
        let auditReport = RuleEngine.audit(projects: combinedProjects)

        let byID = Dictionary(uniqueKeysWithValues: combinedProjects.map { ($0.id, $0) })
        let addedHierarchyPaths = newProjects.map { project -> String in
            var parts = [project.title]
            var currentParent = project.parentID
            var guardCount = 0
            while let pid = currentParent, let parent = byID[pid], guardCount < 16 {
                parts.insert(parent.title, at: 0)
                currentParent = parent.parentID
                guardCount += 1
            }
            return parts.joined(separator: " > ")
        }

        if !dryRun {
            try execute("BEGIN IMMEDIATE;")
            do {
                for project in sortProjectsTopologically(newProjects) {
                    try upsertProject(project)
                }
                for filter in sortFiltersTopologically(newFilters) {
                    try upsertFilter(filter)
                }
                try execute("COMMIT;")
            } catch {
                _ = try? execute("ROLLBACK;")
                throw error
            }
        }

        return StarterPackApplyReport(
            packID: pack.id,
            packName: pack.name,
            packVersion: pack.packVersion,
            dryRun: dryRun,
            addedProjectCount: newProjects.count,
            skippedProjectCount: pack.projects.count - newProjects.count,
            addedFilterCount: newFilters.count,
            skippedFilterCount: pack.filters.count - newFilters.count,
            projectHierarchyAdditions: addedHierarchyPaths,
            auditReport: auditReport
        )
    }

    public func upsertDevice(_ device: Device) throws {
        var stmt: OpaquePointer?
        try prepare(
            """
            INSERT INTO devices (id, global_id, platform, display_name, last_seen_at)
            VALUES (?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                global_id = excluded.global_id,
                platform = excluded.platform,
                display_name = excluded.display_name,
                last_seen_at = excluded.last_seen_at;
            """,
            statement: &stmt
        )
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: device.id)
        bindText(stmt, index: 2, value: device.globalID)
        bindText(stmt, index: 3, value: device.platform.rawValue)
        bindText(stmt, index: 4, value: device.displayName)
        bindText(stmt, index: 5, value: device.lastSeenAt)
        try stepDone(stmt)
    }

    public func upsertApplication(_ app: Application) throws {
        var stmt: OpaquePointer?
        try prepare(
            """
            INSERT INTO applications (id, platform, identifier, display_name, category_hint)
            VALUES (?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                platform = excluded.platform,
                identifier = excluded.identifier,
                display_name = excluded.display_name,
                category_hint = excluded.category_hint;
            """,
            statement: &stmt
        )
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: app.id)
        bindText(stmt, index: 2, value: app.platform.rawValue)
        bindText(stmt, index: 3, value: app.identifier)
        bindText(stmt, index: 4, value: app.displayName)
        bindOptionalText(stmt, index: 5, value: app.categoryHint)
        try stepDone(stmt)
    }

    @discardableResult
    public func ingestImportBatch(_ batch: ImportBatch) throws -> Bool {
        switch try commitImportBatch(batch) {
        case .committed:
            return true
        case .alreadyImported:
            return false
        }
    }

    public func upsertProject(_ project: Project) throws {
        if let rate = project.hourlyRateMinor, rate < 0 {
            throw SQLiteStoreError.invalidField("hourlyRateMinor must be non-negative.")
        }
        if let code = project.currencyCode, !BillingResolver.isValidCurrencyCode(code) {
            throw SQLiteStoreError.invalidField("currencyCode '\(code)' must be an ISO 4217 three-letter uppercase code.")
        }

        let canonicalRuleJSON: String?
        if let ruleSpec = project.ruleSpec {
            do {
                canonicalRuleJSON = try ruleSpec.toCanonicalJSONString()
            } catch {
                throw SQLiteStoreError.invalidPredicateAST("Failed to encode RuleSpec for project '\(project.id)': \(error.localizedDescription)")
            }
        } else {
            canonicalRuleJSON = nil
        }

        var stmt: OpaquePointer?
        try prepare(
            """
            INSERT INTO projects (
                id, parent_id, title, color, icon, pattern, sort_order, productivity_score,
                rule_spec_json, rule_priority, default_billing_status,
                hourly_rate_minor, currency_code, client_name
            )
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                parent_id = excluded.parent_id,
                title = excluded.title,
                color = excluded.color,
                icon = excluded.icon,
                pattern = excluded.pattern,
                sort_order = excluded.sort_order,
                productivity_score = excluded.productivity_score,
                rule_spec_json = excluded.rule_spec_json,
                rule_priority = excluded.rule_priority,
                default_billing_status = excluded.default_billing_status,
                hourly_rate_minor = excluded.hourly_rate_minor,
                currency_code = excluded.currency_code,
                client_name = excluded.client_name;
            """,
            statement: &stmt
        )
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: project.id)
        bindOptionalText(stmt, index: 2, value: project.parentID)
        bindText(stmt, index: 3, value: project.title)
        bindOptionalText(stmt, index: 4, value: project.color)
        bindOptionalText(stmt, index: 5, value: project.icon)
        bindOptionalText(stmt, index: 6, value: project.pattern?.rawValue)
        sqlite3_bind_int64(stmt, 7, Int64(project.sortOrder))
        sqlite3_bind_int64(stmt, 8, Int64(project.productivityScore))
        bindOptionalText(stmt, index: 9, value: canonicalRuleJSON)
        sqlite3_bind_int64(stmt, 10, Int64(project.rulePriority))
        bindOptionalText(stmt, index: 11, value: project.defaultBillingStatus?.rawValue)
        bindOptionalInt(stmt, index: 12, value: project.hourlyRateMinor)
        bindOptionalText(stmt, index: 13, value: project.currencyCode)
        bindOptionalText(stmt, index: 14, value: project.clientName)
        try stepDone(stmt)
    }

    public func upsertFilter(_ filter: Filter) throws {
        let canonicalFilterJSON: String
        do {
            canonicalFilterJSON = try filter.filterSpec.toCanonicalJSONString()
        } catch {
            throw SQLiteStoreError.invalidPredicateAST("Failed to encode FilterSpec for filter '\(filter.id)': \(error.localizedDescription)")
        }

        var stmt: OpaquePointer?
        try prepare(
            """
            INSERT INTO filters (id, parent_id, title, filter_spec_json, sort_order)
            VALUES (?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                parent_id = excluded.parent_id,
                title = excluded.title,
                filter_spec_json = excluded.filter_spec_json,
                sort_order = excluded.sort_order;
            """,
            statement: &stmt
        )
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: filter.id)
        bindOptionalText(stmt, index: 2, value: filter.parentID)
        bindText(stmt, index: 3, value: filter.title)
        bindText(stmt, index: 4, value: canonicalFilterJSON)
        sqlite3_bind_int64(stmt, 5, Int64(filter.sortOrder))
        try stepDone(stmt)
    }

    public func upsertAppActivity(_ activity: AppActivity) throws {
        var stmt: OpaquePointer?
        try prepare(
            """
            INSERT OR REPLACE INTO app_activities
                (id, device_id, application_id, domain, title, path, project_id, project_assignment_source, is_project_locked, rule_id, start_at, end_at, source, billing_status, is_deleted)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """,
            statement: &stmt
        )
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: activity.id)
        bindText(stmt, index: 2, value: activity.deviceID)
        bindText(stmt, index: 3, value: activity.applicationID)
        bindOptionalText(stmt, index: 4, value: activity.domain)
        bindOptionalText(stmt, index: 5, value: activity.title)
        bindOptionalText(stmt, index: 6, value: activity.path)
        bindOptionalText(stmt, index: 7, value: activity.projectID)
        bindText(stmt, index: 8, value: activity.projectAssignmentSource.rawValue)
        sqlite3_bind_int(stmt, 9, activity.isProjectLocked ? 1 : 0)
        bindOptionalText(stmt, index: 10, value: activity.ruleID)
        bindText(stmt, index: 11, value: activity.startAt)
        bindOptionalText(stmt, index: 12, value: activity.endAt)
        bindText(stmt, index: 13, value: activity.source.rawValue)
        bindOptionalText(stmt, index: 14, value: activity.billingStatus?.rawValue)
        sqlite3_bind_int(stmt, 15, activity.isDeleted ? 1 : 0)
        try stepDone(stmt)
    }

    public func upsertTaskActivity(_ activity: TaskActivity) throws {
        var stmt: OpaquePointer?
        try prepare(
            """
            INSERT OR REPLACE INTO task_activities
                (id, device_id, project_id, title, notes, start_at, end_at, overlap_policy, source, billing_status, is_deleted)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """,
            statement: &stmt
        )
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: activity.id)
        bindOptionalText(stmt, index: 2, value: activity.deviceID)
        bindOptionalText(stmt, index: 3, value: activity.projectID)
        bindText(stmt, index: 4, value: activity.title)
        bindOptionalText(stmt, index: 5, value: activity.notes)
        bindText(stmt, index: 6, value: activity.startAt)
        bindOptionalText(stmt, index: 7, value: activity.endAt)
        bindText(stmt, index: 8, value: activity.overlapPolicy.rawValue)
        bindText(stmt, index: 9, value: activity.source.rawValue)
        bindOptionalText(stmt, index: 10, value: activity.billingStatus?.rawValue)
        sqlite3_bind_int(stmt, 11, activity.isDeleted ? 1 : 0)
        try stepDone(stmt)
    }

    private func insertImportBatchMetadata(_ batch: ImportBatch, normalizedHash: String) throws {
        var stmt: OpaquePointer?
        try prepare(
            """
            INSERT INTO import_batches
                (id, schema_version, device_id, source, origin_tool, file_hash, replacement_mode, supersedes_batch_id, imported_at, record_count)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """,
            statement: &stmt
        )
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: batch.id)
        bindText(stmt, index: 2, value: batch.schemaVersion)
        bindText(stmt, index: 3, value: batch.deviceID)
        bindText(stmt, index: 4, value: batch.source.rawValue)
        bindOptionalText(stmt, index: 5, value: batch.originTool)
        bindText(stmt, index: 6, value: normalizedHash)
        bindText(stmt, index: 7, value: batch.replacementMode.rawValue)
        bindOptionalText(stmt, index: 8, value: batch.supersedesBatchID)
        bindText(stmt, index: 9, value: batch.importedAt)
        sqlite3_bind_int64(stmt, 10, Int64(batch.recordCount))
        try stepDone(stmt)
    }

    public func listProjects() throws -> [Project] {
        var stmt: OpaquePointer?
        try prepare(
            """
            SELECT id, parent_id, title, color, icon, pattern, sort_order, productivity_score,
                   rule_spec_json, rule_priority, default_billing_status, hourly_rate_minor,
                   currency_code, client_name
            FROM projects
            ORDER BY sort_order ASC, id ASC;
            """,
            statement: &stmt
        )
        defer { sqlite3_finalize(stmt) }
        var results: [Project] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let projectID = columnText(stmt, 0) ?? ""
            let ruleSpec: RuleSpec?
            if let ruleJSON = columnText(stmt, 8), !ruleJSON.isEmpty {
                do {
                    ruleSpec = try RuleSpec.fromJSONString(ruleJSON)
                } catch {
                    throw SQLiteStoreError.invalidPredicateAST("Failed to decode RuleSpec for project '\(projectID)': \(error.localizedDescription)")
                }
            } else {
                ruleSpec = nil
            }
            let rate: Int? = sqlite3_column_type(stmt, 11) == SQLITE_NULL ? nil : Int(sqlite3_column_int64(stmt, 11))
            results.append(
                Project(
                    id: projectID,
                    parentID: columnText(stmt, 1),
                    title: columnText(stmt, 2) ?? "",
                    color: columnText(stmt, 3),
                    icon: columnText(stmt, 4),
                    pattern: columnText(stmt, 5).flatMap(ProjectPattern.init(rawValue:)),
                    sortOrder: Int(sqlite3_column_int64(stmt, 6)),
                    productivityScore: Int(sqlite3_column_int64(stmt, 7)),
                    ruleSpec: ruleSpec,
                    rulePriority: Int(sqlite3_column_int64(stmt, 9)),
                    defaultBillingStatus: columnText(stmt, 10).flatMap(BillingStatus.init(rawValue:)),
                    hourlyRateMinor: rate,
                    currencyCode: columnText(stmt, 12),
                    clientName: columnText(stmt, 13)
                )
            )
        }
        return results
    }

    public func fetchProjectsByID() throws -> [String: Project] {
        Dictionary(uniqueKeysWithValues: try listProjects().map { ($0.id, $0) })
    }

    public func fetchFiltersByID() throws -> [String: Filter] {
        Dictionary(uniqueKeysWithValues: try listFilters().map { ($0.id, $0) })
    }

    public func fetchApplicationsByID() throws -> [String: Application] {
        Dictionary(uniqueKeysWithValues: try listApplications().map { ($0.id, $0) })
    }

    public func listFilters() throws -> [Filter] {
        var stmt: OpaquePointer?
        try prepare(
            "SELECT id, parent_id, title, filter_spec_json, sort_order FROM filters ORDER BY sort_order ASC, id ASC;",
            statement: &stmt
        )
        defer { sqlite3_finalize(stmt) }
        var results: [Filter] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let filterID = columnText(stmt, 0) ?? ""
            let filterJSON = columnText(stmt, 3) ?? ""
            let filterSpec: FilterSpec
            do {
                filterSpec = try FilterSpec.fromJSONString(filterJSON)
            } catch {
                throw SQLiteStoreError.invalidPredicateAST("Failed to decode FilterSpec for filter '\(filterID)': \(error.localizedDescription)")
            }
            results.append(
                Filter(
                    id: filterID,
                    parentID: columnText(stmt, 1),
                    title: columnText(stmt, 2) ?? "",
                    filterSpec: filterSpec,
                    sortOrder: Int(sqlite3_column_int64(stmt, 4))
                )
            )
        }
        return results
    }

    public func listApplications() throws -> [Application] {
        var stmt: OpaquePointer?
        try prepare(
            "SELECT id, platform, identifier, display_name, category_hint FROM applications ORDER BY id ASC;",
            statement: &stmt
        )
        defer { sqlite3_finalize(stmt) }
        var results: [Application] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            results.append(
                Application(
                    id: columnText(stmt, 0) ?? "",
                    platform: Platform(rawValue: columnText(stmt, 1) ?? "macos") ?? .macos,
                    identifier: columnText(stmt, 2) ?? "",
                    displayName: columnText(stmt, 3) ?? "",
                    categoryHint: columnText(stmt, 4)
                )
            )
        }
        return results
    }

    public func listAppActivities() throws -> [AppActivity] {
        var stmt: OpaquePointer?
        try prepare(
            "SELECT id, device_id, application_id, domain, title, path, project_id, project_assignment_source, is_project_locked, rule_id, start_at, end_at, source, billing_status, is_deleted FROM app_activities ORDER BY start_at ASC, id ASC;",
            statement: &stmt
        )
        defer { sqlite3_finalize(stmt) }
        var results: [AppActivity] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            results.append(
                AppActivity(
                    id: columnText(stmt, 0) ?? "",
                    deviceID: columnText(stmt, 1) ?? "",
                    applicationID: columnText(stmt, 2) ?? "",
                    domain: columnText(stmt, 3),
                    title: columnText(stmt, 4),
                    path: columnText(stmt, 5),
                    projectID: columnText(stmt, 6),
                    projectAssignmentSource: ProjectAssignmentSource(rawValue: columnText(stmt, 7) ?? "unassigned") ?? .unassigned,
                    isProjectLocked: sqlite3_column_int(stmt, 8) != 0,
                    ruleID: columnText(stmt, 9),
                    startAt: columnText(stmt, 10) ?? "",
                    endAt: columnText(stmt, 11),
                    source: ActivitySource(rawValue: columnText(stmt, 12) ?? "native") ?? .native,
                    billingStatus: columnText(stmt, 13).flatMap(BillingStatus.init(rawValue:)),
                    isDeleted: sqlite3_column_int(stmt, 14) != 0
                )
            )
        }
        return results
    }

    public func listTaskActivities() throws -> [TaskActivity] {
        var stmt: OpaquePointer?
        try prepare(
            "SELECT id, device_id, project_id, title, notes, start_at, end_at, overlap_policy, source, billing_status, is_deleted FROM task_activities ORDER BY start_at ASC, id ASC;",
            statement: &stmt
        )
        defer { sqlite3_finalize(stmt) }
        var results: [TaskActivity] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            results.append(
                TaskActivity(
                    id: columnText(stmt, 0) ?? "",
                    deviceID: columnText(stmt, 1),
                    projectID: columnText(stmt, 2),
                    title: columnText(stmt, 3) ?? "",
                    notes: columnText(stmt, 4),
                    startAt: columnText(stmt, 5) ?? "",
                    endAt: columnText(stmt, 6),
                    overlapPolicy: OverlapPolicy(rawValue: columnText(stmt, 7) ?? "override_auto") ?? .overrideAuto,
                    source: ActivitySource(rawValue: columnText(stmt, 8) ?? "manual") ?? .manual,
                    billingStatus: columnText(stmt, 9).flatMap(BillingStatus.init(rawValue:)),
                    isDeleted: sqlite3_column_int(stmt, 10) != 0
                )
            )
        }
        return results
    }

    // MARK: - Billing Queries & Bulk Updates

    private struct RawActivityRecord {
        let kind: ActivityKind
        let id: String
        let label: String
        let projectID: String?
        let startAt: String
        let endAt: String?
        let explicitBillingStatus: BillingStatus?
    }

    private func fetchActiveActivityRecords(appsByID: [String: Application]) throws -> [RawActivityRecord] {
        var records: [RawActivityRecord] = []

        for activity in try listAppActivities() where !activity.isDeleted {
            let appName = appsByID[activity.applicationID]?.displayName ?? activity.applicationID
            let label: String
            if let title = activity.title, !title.isEmpty {
                label = "\(appName) - \(title)"
            } else if let domain = activity.domain, !domain.isEmpty {
                label = "\(appName) (\(domain))"
            } else {
                label = appName
            }
            records.append(
                RawActivityRecord(
                    kind: .appActivity,
                    id: activity.id,
                    label: label,
                    projectID: activity.projectID,
                    startAt: activity.startAt,
                    endAt: activity.endAt,
                    explicitBillingStatus: activity.billingStatus
                )
            )
        }

        for activity in try listTaskActivities() where !activity.isDeleted {
            records.append(
                RawActivityRecord(
                    kind: .taskActivity,
                    id: activity.id,
                    label: activity.title,
                    projectID: activity.projectID,
                    startAt: activity.startAt,
                    endAt: activity.endAt,
                    explicitBillingStatus: activity.billingStatus
                )
            )
        }

        return records.sorted { lhs, rhs in
            if lhs.startAt != rhs.startAt { return lhs.startAt < rhs.startAt }
            if lhs.kind.rawValue != rhs.kind.rawValue { return lhs.kind.rawValue < rhs.kind.rawValue }
            return lhs.id < rhs.id
        }
    }

    private func matchesFilter(
        record: RawActivityRecord,
        project: Project?,
        effectiveStatus: BillingStatus?,
        filter: BillingFilter
    ) -> Bool {
        if let filterStatus = filter.billingStatus {
            let normalizedStatus = effectiveStatus ?? .undetermined
            if normalizedStatus != filterStatus { return false }
        }
        if let projectID = filter.projectID, record.projectID != projectID { return false }
        if let clientName = filter.clientName, project?.clientName != clientName { return false }
        if let startAfter = filter.startAfter {
            if let afterDate = BillingResolver.parseISO8601(startAfter),
               let recordStart = BillingResolver.parseISO8601(record.startAt) {
                if recordStart < afterDate { return false }
            } else if record.startAt < startAfter {
                return false
            }
        }
        if let endBefore = filter.endBefore {
            guard let recordEndAt = record.endAt else { return false }
            if let beforeDate = BillingResolver.parseISO8601(endBefore),
               let recordEnd = BillingResolver.parseISO8601(recordEndAt) {
                if recordEnd > beforeDate { return false }
            } else if recordEndAt > endBefore {
                return false
            }
        }
        return true
    }

    public func queryBillingReport(filter: BillingFilter = BillingFilter()) throws -> BillingReport {
        let projectsByID = try fetchProjectsByID()
        let appsByID = try fetchApplicationsByID()
        let records = try fetchActiveActivityRecords(appsByID: appsByID)

        var entries: [BillingExportEntry] = []
        for record in records {
            let project = record.projectID.flatMap { projectsByID[$0] }
            let effectiveStatus = BillingResolver.effectiveStatus(
                activityStatus: record.explicitBillingStatus,
                project: project
            )
            guard matchesFilter(record: record, project: project, effectiveStatus: effectiveStatus, filter: filter) else {
                continue
            }
            let duration = BillingResolver.durationSeconds(startAt: record.startAt, endAt: record.endAt)
            let isBillable = effectiveStatus?.isBillable ?? false
            let billableDuration = isBillable ? duration : 0
            let rate = project?.hourlyRateMinor
            let currency = project?.currencyCode
            let amount: Int? = (billableDuration > 0 && rate != nil && currency != nil)
                ? BillingResolver.billableAmountMinor(durationSeconds: billableDuration, hourlyRateMinor: rate!)
                : nil

            entries.append(
                BillingExportEntry(
                    kind: record.kind,
                    id: record.id,
                    label: record.label,
                    projectID: record.projectID,
                    projectTitle: project?.title,
                    clientName: project?.clientName,
                    startAt: record.startAt,
                    endAt: record.endAt,
                    durationSeconds: duration,
                    billingStatus: effectiveStatus,
                    billableDurationSeconds: billableDuration,
                    hourlyRateMinor: rate,
                    billableAmountMinor: amount,
                    currencyCode: currency
                )
            )
        }
        return BillingResolver.buildReport(entries: entries)
    }

    public func previewBulkBillingStatusUpdate(
        filter: BillingFilter,
        targetStatus: BillingStatus
    ) throws -> BillingUpdatePreview {
        let projectsByID = try fetchProjectsByID()
        let appsByID = try fetchApplicationsByID()
        let records = try fetchActiveActivityRecords(appsByID: appsByID)

        var items: [BillingUpdateItem] = []
        for record in records {
            let project = record.projectID.flatMap { projectsByID[$0] }
            let effectiveStatus = BillingResolver.effectiveStatus(
                activityStatus: record.explicitBillingStatus,
                project: project
            )
            guard matchesFilter(record: record, project: project, effectiveStatus: effectiveStatus, filter: filter) else {
                continue
            }
            let duration = BillingResolver.durationSeconds(startAt: record.startAt, endAt: record.endAt)
            items.append(
                BillingUpdateItem(
                    kind: record.kind,
                    id: record.id,
                    label: record.label,
                    projectID: record.projectID,
                    currentExplicitStatus: record.explicitBillingStatus,
                    currentEffectiveStatus: effectiveStatus,
                    targetStatus: targetStatus,
                    durationSeconds: duration
                )
            )
        }
        return BillingUpdatePreview(
            dryRun: true,
            targetStatus: targetStatus,
            matchedCount: items.count,
            updatedCount: 0,
            items: items
        )
    }

    public func applyBulkBillingStatusUpdate(
        filter: BillingFilter,
        targetStatus: BillingStatus
    ) throws -> BillingUpdatePreview {
        let preview = try previewBulkBillingStatusUpdate(filter: filter, targetStatus: targetStatus)
        guard !preview.items.isEmpty else {
            return BillingUpdatePreview(dryRun: false, targetStatus: targetStatus, matchedCount: 0, updatedCount: 0, items: [])
        }
        try execute("BEGIN IMMEDIATE;")
        do {
            var updateAppStmt: OpaquePointer?
            var updateTaskStmt: OpaquePointer?
            try prepare("UPDATE app_activities SET billing_status = ? WHERE id = ?;", statement: &updateAppStmt)
            defer { sqlite3_finalize(updateAppStmt) }
            try prepare("UPDATE task_activities SET billing_status = ? WHERE id = ?;", statement: &updateTaskStmt)
            defer { sqlite3_finalize(updateTaskStmt) }

            for item in preview.items {
                let stmt = item.kind == .appActivity ? updateAppStmt : updateTaskStmt
                sqlite3_reset(stmt)
                sqlite3_clear_bindings(stmt)
                bindText(stmt, index: 1, value: targetStatus.rawValue)
                bindText(stmt, index: 2, value: item.id)
                try stepDone(stmt)
            }
            try execute("COMMIT;")
        } catch {
            _ = try? execute("ROLLBACK;")
            throw error
        }
        return BillingUpdatePreview(
            dryRun: false,
            targetStatus: targetStatus,
            matchedCount: preview.items.count,
            updatedCount: preview.items.count,
            items: preview.items
        )
    }

    public func importBatchCount() throws -> Int {
        var stmt: OpaquePointer?
        try prepare("SELECT COUNT(*) FROM import_batches;", statement: &stmt)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return 0 }
        return Int(sqlite3_column_int64(stmt, 0))
    }

    private func sortProjectsTopologically(_ projects: [Project]) -> [Project] {
        var remaining = projects
        var insertedIDs = Set<String>()
        let allIDs = Set(projects.map(\.id))
        var ordered: [Project] = []
        var progress = true

        while !remaining.isEmpty && progress {
            progress = false
            var next: [Project] = []
            for project in remaining {
                if let pid = project.parentID, allIDs.contains(pid), !insertedIDs.contains(pid) {
                    next.append(project)
                } else {
                    ordered.append(project)
                    insertedIDs.insert(project.id)
                    progress = true
                }
            }
            remaining = next
        }
        ordered.append(contentsOf: remaining)
        return ordered
    }

    private func sortFiltersTopologically(_ filters: [Filter]) -> [Filter] {
        var remaining = filters
        var insertedIDs = Set<String>()
        let allIDs = Set(filters.map(\.id))
        var ordered: [Filter] = []
        var progress = true

        while !remaining.isEmpty && progress {
            progress = false
            var next: [Filter] = []
            for filter in remaining {
                if let pid = filter.parentID, allIDs.contains(pid), !insertedIDs.contains(pid) {
                    next.append(filter)
                } else {
                    ordered.append(filter)
                    insertedIDs.insert(filter.id)
                    progress = true
                }
            }
            remaining = next
        }
        ordered.append(contentsOf: remaining)
        return ordered
    }

    private func execute(_ sql: String) throws {
        var errorMessage: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(db, sql, nil, nil, &errorMessage)
        if rc != SQLITE_OK {
            let msg = errorMessage.map { String(cString: $0) } ?? lastErrorMessage()
            if let errorMessage { sqlite3_free(errorMessage) }
            throw SQLiteStoreError.executionFailed(msg)
        }
    }

    private func prepare(_ sql: String, statement: inout OpaquePointer?) throws {
        let rc = sqlite3_prepare_v2(db, sql, -1, &statement, nil)
        guard rc == SQLITE_OK else {
            throw SQLiteStoreError.prepareFailed(lastErrorMessage())
        }
    }

    private func stepDone(_ stmt: OpaquePointer?) throws {
        let rc = sqlite3_step(stmt)
        guard rc == SQLITE_DONE else {
            throw SQLiteStoreError.stepFailed(lastErrorMessage())
        }
    }

    private func bindText(_ stmt: OpaquePointer?, index: Int32, value: String) {
        sqlite3_bind_text(stmt, index, value, -1, sqliteTransient)
    }

    private func bindOptionalText(_ stmt: OpaquePointer?, index: Int32, value: String?) {
        if let value {
            sqlite3_bind_text(stmt, index, value, -1, sqliteTransient)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private func bindOptionalInt(_ stmt: OpaquePointer?, index: Int32, value: Int?) {
        if let value {
            sqlite3_bind_int64(stmt, index, Int64(value))
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private func columnText(_ stmt: OpaquePointer?, _ index: Int32) -> String? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL,
              let cStr = sqlite3_column_text(stmt, index)
        else {
            return nil
        }
        return String(cString: cStr)
    }

    private func lastErrorMessage() -> String {
        guard let db else { return "database closed" }
        return String(cString: sqlite3_errmsg(db))
    }
}
