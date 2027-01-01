import Foundation
import CSQLite

private let SQLITE_TRANSIENT_DESTRUCTOR = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public enum SQLiteStoreError: Error, Equatable, CustomStringConvertible {
    case openFailed(String)
    case executionFailed(String)
    case invalidField(String)

    public var description: String {
        switch self {
        case .openFailed(let message):
            return "SQLite open failed: \(message)"
        case .executionFailed(let message):
            return "SQLite execution failed: \(message)"
        case .invalidField(let message):
            return "Invalid field: \(message)"
        }
    }
}

public final class SQLiteStore {
    private var db: OpaquePointer?
    public let path: String

    public init(path: String) throws {
        self.path = path
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        let rc = sqlite3_open_v2(path, &handle, flags, nil)
        guard rc == SQLITE_OK, let opened = handle else {
            let msg = handle.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "Unknown error"
            if let handle { sqlite3_close(handle) }
            throw SQLiteStoreError.openFailed(msg)
        }
        self.db = opened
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
        try execute("PRAGMA journal_mode = WAL;")
    }

    public func journalMode() throws -> String {
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "PRAGMA journal_mode;", -1, &stmt, nil) == SQLITE_OK else {
            throw SQLiteStoreError.executionFailed(lastErrorMessage())
        }
        guard sqlite3_step(stmt) == SQLITE_ROW, let text = sqlite3_column_text(stmt, 0) else {
            throw SQLiteStoreError.executionFailed(lastErrorMessage())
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
            parent_id TEXT REFERENCES projects(id),
            title TEXT NOT NULL,
            color TEXT,
            sort_order INTEGER NOT NULL DEFAULT 0,
            productivity_score INTEGER NOT NULL DEFAULT 0,
            rule_spec_json TEXT,
            rule_priority INTEGER NOT NULL DEFAULT 0,
            default_billing_status TEXT,
            hourly_rate_minor INTEGER CHECK (hourly_rate_minor IS NULL OR hourly_rate_minor >= 0),
            currency_code TEXT,
            client_name TEXT
        );

        CREATE TABLE IF NOT EXISTS filters (
            id TEXT PRIMARY KEY,
            parent_id TEXT REFERENCES filters(id),
            title TEXT NOT NULL,
            filter_spec_json TEXT NOT NULL,
            sort_order INTEGER NOT NULL DEFAULT 0
        );

        CREATE TABLE IF NOT EXISTS app_activities (
            id TEXT PRIMARY KEY,
            device_id TEXT NOT NULL REFERENCES devices(id),
            application_id TEXT NOT NULL REFERENCES applications(id),
            domain TEXT,
            title TEXT,
            path TEXT,
            project_id TEXT REFERENCES projects(id),
            start_at TEXT NOT NULL,
            end_at TEXT NOT NULL,
            source TEXT NOT NULL,
            billing_status TEXT,
            is_deleted INTEGER NOT NULL DEFAULT 0
        );

        CREATE TABLE IF NOT EXISTS task_activities (
            id TEXT PRIMARY KEY,
            device_id TEXT REFERENCES devices(id),
            project_id TEXT REFERENCES projects(id),
            title TEXT NOT NULL,
            notes TEXT,
            start_at TEXT NOT NULL,
            end_at TEXT NOT NULL,
            source TEXT NOT NULL,
            billing_status TEXT,
            is_deleted INTEGER NOT NULL DEFAULT 0
        );

        CREATE TABLE IF NOT EXISTS import_batches (
            id TEXT PRIMARY KEY,
            schema_version TEXT NOT NULL,
            device_id TEXT NOT NULL,
            source TEXT NOT NULL,
            file_hash TEXT NOT NULL,
            imported_at TEXT NOT NULL,
            record_count INTEGER NOT NULL,
            UNIQUE(device_id, source, file_hash)
        );
        """
        try execute(ddl)
    }

    // MARK: - Upserts

    public func upsertDevice(_ device: Device) throws {
        let sql = """
        INSERT INTO devices (id, global_id, platform, display_name, last_seen_at)
        VALUES (?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
            global_id = excluded.global_id,
            platform = excluded.platform,
            display_name = excluded.display_name,
            last_seen_at = excluded.last_seen_at;
        """
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, device.id)
        bindText(stmt, 2, device.globalID)
        bindText(stmt, 3, device.platform.rawValue)
        bindText(stmt, 4, device.displayName)
        bindText(stmt, 5, device.lastSeenAt)
        try stepDone(stmt)
    }

    public func upsertApplication(_ app: Application) throws {
        let sql = """
        INSERT INTO applications (id, platform, identifier, display_name, category_hint)
        VALUES (?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
            platform = excluded.platform,
            identifier = excluded.identifier,
            display_name = excluded.display_name,
            category_hint = excluded.category_hint;
        """
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, app.id)
        bindText(stmt, 2, app.platform.rawValue)
        bindText(stmt, 3, app.identifier)
        bindText(stmt, 4, app.displayName)
        bindOptionalText(stmt, 5, app.categoryHint)
        try stepDone(stmt)
    }

    public func upsertProject(_ project: Project) throws {
        if let rate = project.hourlyRateMinor, rate < 0 {
            throw SQLiteStoreError.invalidField("hourlyRateMinor must be non-negative.")
        }
        if let code = project.currencyCode, !BillingResolver.isValidCurrencyCode(code) {
            throw SQLiteStoreError.invalidField("currencyCode '\(code)' must be an ISO 4217 three-letter uppercase code.")
        }

        let sql = """
        INSERT INTO projects (
            id, parent_id, title, color, sort_order, productivity_score,
            rule_spec_json, rule_priority, default_billing_status,
            hourly_rate_minor, currency_code, client_name
        )
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
            parent_id = excluded.parent_id,
            title = excluded.title,
            color = excluded.color,
            sort_order = excluded.sort_order,
            productivity_score = excluded.productivity_score,
            rule_spec_json = excluded.rule_spec_json,
            rule_priority = excluded.rule_priority,
            default_billing_status = excluded.default_billing_status,
            hourly_rate_minor = excluded.hourly_rate_minor,
            currency_code = excluded.currency_code,
            client_name = excluded.client_name;
        """
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, project.id)
        bindOptionalText(stmt, 2, project.parentID)
        bindText(stmt, 3, project.title)
        bindOptionalText(stmt, 4, project.color)
        sqlite3_bind_int64(stmt, 5, Int64(project.sortOrder))
        sqlite3_bind_int64(stmt, 6, Int64(project.productivityScore))
        bindOptionalText(stmt, 7, project.ruleSpecJSON)
        sqlite3_bind_int64(stmt, 8, Int64(project.rulePriority))
        bindOptionalText(stmt, 9, project.defaultBillingStatus?.rawValue)
        bindOptionalInt(stmt, 10, project.hourlyRateMinor)
        bindOptionalText(stmt, 11, project.currencyCode)
        bindOptionalText(stmt, 12, project.clientName)
        try stepDone(stmt)
    }

    public func upsertAppActivity(_ activity: AppActivity) throws {
        let sql = """
        INSERT INTO app_activities (
            id, device_id, application_id, domain, title, path,
            project_id, start_at, end_at, source, billing_status, is_deleted
        )
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
            device_id = excluded.device_id,
            application_id = excluded.application_id,
            domain = excluded.domain,
            title = excluded.title,
            path = excluded.path,
            project_id = excluded.project_id,
            start_at = excluded.start_at,
            end_at = excluded.end_at,
            source = excluded.source,
            billing_status = excluded.billing_status,
            is_deleted = excluded.is_deleted;
        """
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, activity.id)
        bindText(stmt, 2, activity.deviceID)
        bindText(stmt, 3, activity.applicationID)
        bindOptionalText(stmt, 4, activity.domain)
        bindOptionalText(stmt, 5, activity.title)
        bindOptionalText(stmt, 6, activity.path)
        bindOptionalText(stmt, 7, activity.projectID)
        bindText(stmt, 8, activity.startAt)
        bindText(stmt, 9, activity.endAt)
        bindText(stmt, 10, activity.source.rawValue)
        bindOptionalText(stmt, 11, activity.billingStatus?.rawValue)
        sqlite3_bind_int64(stmt, 12, activity.isDeleted ? 1 : 0)
        try stepDone(stmt)
    }

    public func upsertTaskActivity(_ activity: TaskActivity) throws {
        let sql = """
        INSERT INTO task_activities (
            id, device_id, project_id, title, notes,
            start_at, end_at, source, billing_status, is_deleted
        )
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
            device_id = excluded.device_id,
            project_id = excluded.project_id,
            title = excluded.title,
            notes = excluded.notes,
            start_at = excluded.start_at,
            end_at = excluded.end_at,
            source = excluded.source,
            billing_status = excluded.billing_status,
            is_deleted = excluded.is_deleted;
        """
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, activity.id)
        bindOptionalText(stmt, 2, activity.deviceID)
        bindOptionalText(stmt, 3, activity.projectID)
        bindText(stmt, 4, activity.title)
        bindOptionalText(stmt, 5, activity.notes)
        bindText(stmt, 6, activity.startAt)
        bindText(stmt, 7, activity.endAt)
        bindText(stmt, 8, activity.source.rawValue)
        bindOptionalText(stmt, 9, activity.billingStatus?.rawValue)
        sqlite3_bind_int64(stmt, 10, activity.isDeleted ? 1 : 0)
        try stepDone(stmt)
    }

    /// Idempotently ingests an `ImportBatch` keyed on `(deviceID, source, fileHash)`.
    /// Returns `true` if newly imported, `false` if already present.
    @discardableResult
    public func ingestImportBatch(_ batch: ImportBatch) throws -> Bool {
        try execute("BEGIN IMMEDIATE;")
        do {
            let checkSQL = """
            SELECT 1 FROM import_batches WHERE device_id = ? AND source = ? AND file_hash = ? LIMIT 1;
            """
            let checkStmt = try prepare(checkSQL)
            defer { sqlite3_finalize(checkStmt) }
            bindText(checkStmt, 1, batch.deviceID)
            bindText(checkStmt, 2, batch.source.rawValue)
            bindText(checkStmt, 3, batch.fileHash)
            if sqlite3_step(checkStmt) == SQLITE_ROW {
                try execute("ROLLBACK;")
                return false
            }

            for device in batch.devices {
                try upsertDevice(device)
            }
            for app in batch.applications {
                try upsertApplication(app)
            }
            for project in batch.projects {
                try upsertProject(project)
            }
            for session in batch.activities {
                switch session {
                case .app(let appActivity):
                    try upsertAppActivity(appActivity)
                case .task(let taskActivity):
                    try upsertTaskActivity(taskActivity)
                }
            }

            let insertSQL = """
            INSERT INTO import_batches (id, schema_version, device_id, source, file_hash, imported_at, record_count)
            VALUES (?, ?, ?, ?, ?, ?, ?);
            """
            let insertStmt = try prepare(insertSQL)
            defer { sqlite3_finalize(insertStmt) }
            bindText(insertStmt, 1, batch.id)
            bindText(insertStmt, 2, batch.schemaVersion)
            bindText(insertStmt, 3, batch.deviceID)
            bindText(insertStmt, 4, batch.source.rawValue)
            bindText(insertStmt, 5, batch.fileHash)
            bindText(insertStmt, 6, batch.importedAt)
            sqlite3_bind_int64(insertStmt, 7, Int64(batch.recordCount))
            try stepDone(insertStmt)

            try execute("COMMIT;")
            return true
        } catch {
            try? execute("ROLLBACK;")
            throw error
        }
    }

    // MARK: - Queries & Billing Reports

    public func fetchProjectsByID() throws -> [String: Project] {
        let sql = """
        SELECT id, parent_id, title, color, sort_order, productivity_score,
               rule_spec_json, rule_priority, default_billing_status,
               hourly_rate_minor, currency_code, client_name
        FROM projects;
        """
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        var result: [String: Project] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = columnText(stmt, 0) ?? ""
            let project = Project(
                id: id,
                parentID: columnText(stmt, 1),
                title: columnText(stmt, 2) ?? "",
                color: columnText(stmt, 3),
                sortOrder: Int(sqlite3_column_int64(stmt, 4)),
                productivityScore: Int(sqlite3_column_int64(stmt, 5)),
                ruleSpecJSON: columnText(stmt, 6),
                rulePriority: Int(sqlite3_column_int64(stmt, 7)),
                defaultBillingStatus: columnText(stmt, 8).flatMap(BillingStatus.init(rawValue:)),
                hourlyRateMinor: columnOptionalInt(stmt, 9),
                currencyCode: columnText(stmt, 10),
                clientName: columnText(stmt, 11)
            )
            result[id] = project
        }
        return result
    }

    public func fetchApplicationsByID() throws -> [String: Application] {
        let sql = """
        SELECT id, platform, identifier, display_name, category_hint
        FROM applications;
        """
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        var result: [String: Application] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = columnText(stmt, 0) ?? ""
            let platform = columnText(stmt, 1).flatMap(Platform.init(rawValue:)) ?? .macos
            let app = Application(
                id: id,
                platform: platform,
                identifier: columnText(stmt, 2) ?? "",
                displayName: columnText(stmt, 3) ?? "",
                categoryHint: columnText(stmt, 4)
            )
            result[id] = app
        }
        return result
    }

    private struct RawActivityRecord {
        let kind: ActivityKind
        let id: String
        let label: String
        let projectID: String?
        let startAt: String
        let endAt: String
        let explicitBillingStatus: BillingStatus?
    }

    private func fetchActiveActivityRecords(appsByID: [String: Application]) throws -> [RawActivityRecord] {
        var records: [RawActivityRecord] = []

        let appSQL = """
        SELECT id, application_id, title, domain, project_id, start_at, end_at, billing_status
        FROM app_activities
        WHERE is_deleted = 0;
        """
        let appStmt = try prepare(appSQL)
        defer { sqlite3_finalize(appStmt) }
        while sqlite3_step(appStmt) == SQLITE_ROW {
            let id = columnText(appStmt, 0) ?? ""
            let applicationID = columnText(appStmt, 1) ?? ""
            let title = columnText(appStmt, 2)
            let domain = columnText(appStmt, 3)
            let projectID = columnText(appStmt, 4)
            let startAt = columnText(appStmt, 5) ?? ""
            let endAt = columnText(appStmt, 6) ?? ""
            let explicitStatus = columnText(appStmt, 7).flatMap(BillingStatus.init(rawValue:))

            let appName = appsByID[applicationID]?.displayName ?? applicationID
            let label: String
            if let title, !title.isEmpty {
                label = "\(appName) - \(title)"
            } else if let domain, !domain.isEmpty {
                label = "\(appName) (\(domain))"
            } else {
                label = appName
            }

            records.append(
                RawActivityRecord(
                    kind: .appActivity,
                    id: id,
                    label: label,
                    projectID: projectID,
                    startAt: startAt,
                    endAt: endAt,
                    explicitBillingStatus: explicitStatus
                )
            )
        }

        let taskSQL = """
        SELECT id, title, project_id, start_at, end_at, billing_status
        FROM task_activities
        WHERE is_deleted = 0;
        """
        let taskStmt = try prepare(taskSQL)
        defer { sqlite3_finalize(taskStmt) }
        while sqlite3_step(taskStmt) == SQLITE_ROW {
            let id = columnText(taskStmt, 0) ?? ""
            let title = columnText(taskStmt, 1) ?? ""
            let projectID = columnText(taskStmt, 2)
            let startAt = columnText(taskStmt, 3) ?? ""
            let endAt = columnText(taskStmt, 4) ?? ""
            let explicitStatus = columnText(taskStmt, 5).flatMap(BillingStatus.init(rawValue:))

            records.append(
                RawActivityRecord(
                    kind: .taskActivity,
                    id: id,
                    label: title,
                    projectID: projectID,
                    startAt: startAt,
                    endAt: endAt,
                    explicitBillingStatus: explicitStatus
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
            if normalizedStatus != filterStatus {
                return false
            }
        }
        if let projectID = filter.projectID, record.projectID != projectID {
            return false
        }
        if let clientName = filter.clientName, project?.clientName != clientName {
            return false
        }
        if let startAfter = filter.startAfter {
            if let afterDate = BillingResolver.parseISO8601(startAfter),
               let recordStart = BillingResolver.parseISO8601(record.startAt) {
                if recordStart < afterDate { return false }
            } else if record.startAt < startAfter {
                return false
            }
        }
        if let endBefore = filter.endBefore {
            if let beforeDate = BillingResolver.parseISO8601(endBefore),
               let recordEnd = BillingResolver.parseISO8601(record.endAt) {
                if recordEnd > beforeDate { return false }
            } else if record.endAt > endBefore {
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

            guard matchesFilter(
                record: record,
                project: project,
                effectiveStatus: effectiveStatus,
                filter: filter
            ) else {
                continue
            }

            let duration = BillingResolver.durationSeconds(startAt: record.startAt, endAt: record.endAt)
            let isBillable = effectiveStatus?.isBillable ?? false
            let billableDuration = isBillable ? duration : 0
            let rate = project?.hourlyRateMinor
            let currency = project?.currencyCode
            let amount: Int?
            if billableDuration > 0, let rate, currency != nil {
                amount = BillingResolver.billableAmountMinor(
                    durationSeconds: billableDuration,
                    hourlyRateMinor: rate
                )
            } else {
                amount = nil
            }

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

    // MARK: - Bulk Billing Status Update (Dry-Run & Apply)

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
            guard matchesFilter(
                record: record,
                project: project,
                effectiveStatus: effectiveStatus,
                filter: filter
            ) else {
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
            return BillingUpdatePreview(
                dryRun: false,
                targetStatus: targetStatus,
                matchedCount: 0,
                updatedCount: 0,
                items: []
            )
        }

        try execute("BEGIN IMMEDIATE;")
        do {
            let updateAppStmt = try prepare("UPDATE app_activities SET billing_status = ? WHERE id = ?;")
            defer { sqlite3_finalize(updateAppStmt) }
            let updateTaskStmt = try prepare("UPDATE task_activities SET billing_status = ? WHERE id = ?;")
            defer { sqlite3_finalize(updateTaskStmt) }

            for item in preview.items {
                let stmt = item.kind == .appActivity ? updateAppStmt : updateTaskStmt
                sqlite3_reset(stmt)
                sqlite3_clear_bindings(stmt)
                bindText(stmt, 1, targetStatus.rawValue)
                bindText(stmt, 2, item.id)
                try stepDone(stmt)
            }

            try execute("COMMIT;")
        } catch {
            try? execute("ROLLBACK;")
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

    // MARK: - Low-Level SQLite Helpers

    private func execute(_ sql: String) throws {
        var errorMessage: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(db, sql, nil, nil, &errorMessage)
        if rc != SQLITE_OK {
            let msg = errorMessage.map { String(cString: $0) } ?? lastErrorMessage()
            sqlite3_free(errorMessage)
            throw SQLiteStoreError.executionFailed(msg)
        }
    }

    private func prepare(_ sql: String) throws -> OpaquePointer {
        var stmt: OpaquePointer?
        let rc = sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
        guard rc == SQLITE_OK, let prepared = stmt else {
            throw SQLiteStoreError.executionFailed(lastErrorMessage())
        }
        return prepared
    }

    private func stepDone(_ stmt: OpaquePointer) throws {
        let rc = sqlite3_step(stmt)
        guard rc == SQLITE_DONE else {
            throw SQLiteStoreError.executionFailed(lastErrorMessage())
        }
    }

    private func lastErrorMessage() -> String {
        db.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "Unknown SQLite error"
    }

    private func bindText(_ stmt: OpaquePointer, _ index: Int32, _ value: String) {
        sqlite3_bind_text(stmt, index, value, -1, SQLITE_TRANSIENT_DESTRUCTOR)
    }

    private func bindOptionalText(_ stmt: OpaquePointer, _ index: Int32, _ value: String?) {
        if let value {
            sqlite3_bind_text(stmt, index, value, -1, SQLITE_TRANSIENT_DESTRUCTOR)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private func bindOptionalInt(_ stmt: OpaquePointer, _ index: Int32, _ value: Int?) {
        if let value {
            sqlite3_bind_int64(stmt, index, Int64(value))
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private func columnText(_ stmt: OpaquePointer, _ index: Int32) -> String? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL,
              let ptr = sqlite3_column_text(stmt, index) else {
            return nil
        }
        return String(cString: ptr)
    }

    private func columnOptionalInt(_ stmt: OpaquePointer, _ index: Int32) -> Int? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL else {
            return nil
        }
        return Int(sqlite3_column_int64(stmt, index))
    }
}
