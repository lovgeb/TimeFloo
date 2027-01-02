import Foundation
import XCTest
@testable import TimeFlooCore

final class SchemaAndStoreTests: XCTestCase {
    func testSHA256KnownVectors() {
        XCTAssertEqual(
            SHA256Hasher.hexDigest(of: ""),
            "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        )
        XCTAssertEqual(
            SHA256Hasher.hexDigest(of: "abc"),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        )
    }

    func testImportBatchCodableRoundTripWithAllSchemaV1Fields() throws {
        let device = Device(
            id: "dev-mac-1",
            globalID: "00000000-0000-4000-8000-000000000001",
            platform: .macos,
            displayName: "Workstation",
            lastSeenAt: "2026-05-01T12:00:00Z"
        )
        let app = Application(
            id: "app-xcode",
            platform: .macos,
            identifier: "com.apple.dt.Xcode",
            displayName: "Xcode"
        )
        let project = Project(
            id: "proj-eng",
            parentID: nil,
            title: "Engineering",
            color: "#2563EB",
            icon: "code",
            pattern: "diagonal",
            sortOrder: 0,
            productivityScore: 2,
            ruleSpec: RuleSpec(
                predicate: .all([
                    .matcher(.stringOp(field: .applicationIdentifier, op: .equals, value: "com.apple.dt.Xcode")),
                    .matcher(.platformEquals(.macos)),
                ])
            ),
            rulePriority: 10
        )
        let filter = Filter(
            id: "flt-eng",
            parentID: nil,
            title: "Engineering Focus",
            filterSpec: FilterSpec(
                predicate: .all([
                    .matcher(.isDeleted(false)),
                    .matcher(.entityIDEquals(field: .projectID, value: "proj-eng")),
                    .matcher(.productivityScoreCompare(op: .gte, value: 1)),
                ])
            ),
            sortOrder: 0
        )
        let appActivity = AppActivity(
            id: "act-1",
            deviceID: device.id,
            applicationID: app.id,
            domain: "github.com",
            title: nil,
            path: nil,
            projectID: project.id,
            projectAssignmentSource: .rule,
            isProjectLocked: true,
            ruleID: "rule-eng-1",
            startAt: "2026-05-01T09:00:00Z",
            endAt: "2026-05-01T09:45:00Z",
            source: .externalExport
        )
        let taskActivity = TaskActivity(
            id: "task-1",
            deviceID: device.id,
            projectID: project.id,
            title: "Architecture review",
            notes: "Discussed schema v1",
            startAt: "2026-05-01T10:00:00Z",
            endAt: "2026-05-01T10:30:00Z",
            overlapPolicy: .parallelAdditive,
            source: .externalExport
        )
        let summary = DailyUsageSummary(
            schemaVersion: "1.0",
            date: "2026-05-01",
            timeZone: "UTC",
            device: device,
            source: .ocr,
            reconciliationMode: .taskPrecedenceUnion,
            totalDurationSeconds: 3600,
            overlapAdjustedSeconds: 300,
            idleDurationSeconds: 120,
            reviewStatus: .verified,
            ocrMetadata: OCRMetadata(confidence: 0.96, rawTextExcerpt: "Xcode 1h 0m"),
            entries: [
                DailyEntry(
                    application: app,
                    domain: nil,
                    projectID: project.id,
                    categoryHint: "coding",
                    durationSeconds: 3600,
                    sessionCount: 2,
                    reviewStatus: .verified,
                    ocrMetadata: OCRMetadata(confidence: 0.96, rawTextExcerpt: "Xcode 1h 0m")
                ),
            ]
        )
        let batch = ImportBatch(
            schemaVersion: "1.0",
            id: "batch-1",
            deviceID: device.id,
            source: .externalExport,
            originTool: "timing",
            fileHash: SHA256Hasher.hexDigest(of: "fixture"),
            replacementMode: .replaceByDay,
            supersedesBatchID: "batch-0",
            importedAt: "2026-05-01T12:00:00Z",
            devices: [device],
            applications: [app],
            projects: [project],
            filters: [filter],
            activities: [.app(appActivity), .task(taskActivity)],
            dailySummaries: [summary]
        )

        let data = try JSONEncoder().encode(batch)
        let decoded = try JSONDecoder().decode(ImportBatch.self, from: data)
        XCTAssertEqual(decoded, batch)
        XCTAssertEqual(decoded.schemaVersion, "1.0")
        XCTAssertEqual(decoded.source, .externalExport)
        XCTAssertEqual(decoded.originTool, "timing")
        XCTAssertEqual(decoded.replacementMode, .replaceByDay)
        XCTAssertEqual(decoded.supersedesBatchID, "batch-0")
        XCTAssertEqual(decoded.recordCount, 3)
        XCTAssertEqual(decoded.projects[0].icon, "code")
        XCTAssertEqual(decoded.projects[0].pattern, "diagonal")
        XCTAssertEqual(decoded.dailySummaries[0].reconciliationMode, .taskPrecedenceUnion)
        XCTAssertEqual(decoded.dailySummaries[0].overlapAdjustedSeconds, 300)
        XCTAssertEqual(decoded.dailySummaries[0].reviewStatus, .verified)
        XCTAssertEqual(decoded.dailySummaries[0].ocrMetadata?.confidence, 0.96)
    }

    func testSwiftEncodedJSONConformsToSchemaV1AndHasNoLegacyKeys() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]

        // 1. Verify open AppActivity & TaskActivity explicitly encode `"endAt": null` (required in schema/v1).
        let openApp = AppActivity(
            id: "act-open",
            deviceID: "dev-1",
            applicationID: "app-1",
            domain: "swift.org",
            projectID: nil,
            projectAssignmentSource: .unassigned,
            isProjectLocked: false,
            ruleID: nil,
            startAt: "2026-05-01T09:00:00Z",
            endAt: nil,
            source: .native
        )
        let openAppDict = try XCTUnwrap(
            JSONSerialization.jsonObject(with: try encoder.encode(openApp)) as? [String: Any]
        )
        XCTAssertTrue(openAppDict.keys.contains("endAt"))
        XCTAssertTrue(openAppDict["endAt"] is NSNull)
        XCTAssertEqual(openAppDict["projectAssignmentSource"] as? String, "unassigned")
        XCTAssertEqual(openAppDict["isProjectLocked"] as? Bool, false)

        let openTask = TaskActivity(
            id: "task-open",
            deviceID: "dev-1",
            title: "Live Timer",
            startAt: "2026-05-01T09:00:00Z",
            endAt: nil,
            source: .manual
        )
        let openTaskDict = try XCTUnwrap(
            JSONSerialization.jsonObject(with: try encoder.encode(openTask)) as? [String: Any]
        )
        XCTAssertTrue(openTaskDict.keys.contains("endAt"))
        XCTAssertTrue(openTaskDict["endAt"] is NSNull)
        XCTAssertEqual(openTaskDict["overlapPolicy"] as? String, "override_auto")

        // 2. Verify all starter template packs encode structured `ruleSpec` and `filterSpec`
        // with zero legacy `ruleSpecJSON` or `filterSpecJSON` keys.
        for pack in StarterTemplateCatalog.allPacks {
            for project in pack.projects {
                let data = try encoder.encode(project)
                let jsonText = String(decoding: data, as: UTF8.self)
                XCTAssertFalse(jsonText.contains("ruleSpecJSON"), "Project '\(project.id)' must not emit legacy ruleSpecJSON")
                let dict = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
                XCTAssertNil(dict["ruleSpecJSON"])
                if project.ruleSpec != nil {
                    let ruleSpec = try XCTUnwrap(dict["ruleSpec"] as? [String: Any])
                    XCTAssertEqual(ruleSpec["schemaVersion"] as? String, "1.0")
                    XCTAssertNotNil(ruleSpec["predicate"] as? [String: Any])
                }
            }
            for filter in pack.filters {
                let data = try encoder.encode(filter)
                let jsonText = String(decoding: data, as: UTF8.self)
                XCTAssertFalse(jsonText.contains("filterSpecJSON"), "Filter '\(filter.id)' must not emit legacy filterSpecJSON")
                let dict = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
                XCTAssertNil(dict["filterSpecJSON"])
                let filterSpec = try XCTUnwrap(dict["filterSpec"] as? [String: Any])
                XCTAssertEqual(filterSpec["schemaVersion"] as? String, "1.0")
                XCTAssertNotNil(filterSpec["predicate"] as? [String: Any])
            }
        }

        // 3. Verify ImportBatch with starter projects & filters encodes cleanly without legacy keys.
        let pack = StarterTemplateCatalog.softwareEngineeringPack
        let batch = ImportBatch(
            id: "batch-schema-check",
            deviceID: "dev-1",
            source: .externalExport,
            originTool: "timing",
            fileHash: SHA256Hasher.hexDigest(of: "schema-check"),
            importedAt: "2026-05-01T12:00:00Z",
            projects: pack.projects,
            filters: pack.filters
        )
        let batchData = try encoder.encode(batch)
        let batchText = String(decoding: batchData, as: UTF8.self)
        XCTAssertFalse(batchText.contains("ruleSpecJSON"))
        XCTAssertFalse(batchText.contains("filterSpecJSON"))
        let batchDict = try XCTUnwrap(JSONSerialization.jsonObject(with: batchData) as? [String: Any])
        XCTAssertEqual(batchDict["schemaVersion"] as? String, "1.0")
        XCTAssertEqual(batchDict["source"] as? String, "external_export")
        XCTAssertEqual(batchDict["originTool"] as? String, "timing")
        XCTAssertEqual(batchDict["replacementMode"] as? String, "append")
    }

    func testSQLiteStoreUsesWALModePersistsV1ColumnsAndDeduplicatesImportBatches() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("timefloo-store-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbPath = tempDir.appendingPathComponent("timefloo.sqlite").path
        let store = try SQLiteStore(path: dbPath)
        XCTAssertEqual(try store.journalMode(), "wal")

        let device = Device(
            id: "dev-1",
            globalID: "global-1",
            platform: .macos,
            displayName: "Mac",
            lastSeenAt: "2026-05-01T12:00:00Z"
        )
        let app = Application(
            id: "app-1",
            platform: .macos,
            identifier: "com.apple.Safari",
            displayName: "Safari"
        )
        let project = Project(
            id: "proj-1",
            parentID: nil,
            title: "Docs",
            color: "#2563EB",
            icon: "book",
            pattern: "dots",
            sortOrder: 0,
            productivityScore: 1,
            ruleSpec: RuleSpec(predicate: .matcher(.domainOp(op: .suffix, value: "swift.org"))),
            rulePriority: 10
        )
        let filter = Filter(
            id: "flt-1",
            parentID: nil,
            title: "Swift Docs",
            filterSpec: FilterSpec(predicate: .matcher(.entityIDEquals(field: .projectID, value: "proj-1"))),
            sortOrder: 0
        )
        let activity = AppActivity(
            id: "act-1",
            deviceID: device.id,
            applicationID: app.id,
            domain: "swift.org",
            projectID: project.id,
            projectAssignmentSource: .rule,
            isProjectLocked: true,
            ruleID: "rule-docs-1",
            startAt: "2026-05-01T09:00:00Z",
            endAt: "2026-05-01T09:15:00Z",
            source: .externalExport
        )
        let task = TaskActivity(
            id: "task-1",
            deviceID: device.id,
            projectID: project.id,
            title: "Review docs",
            startAt: "2026-05-01T09:15:00Z",
            endAt: "2026-05-01T09:30:00Z",
            overlapPolicy: .fillIdleOnly,
            source: .externalExport
        )
        let batch = ImportBatch(
            id: "batch-1",
            deviceID: device.id,
            source: .externalExport,
            originTool: "timing",
            fileHash: SHA256Hasher.hexDigest(of: "same-export"),
            importedAt: "2026-05-01T12:00:00Z",
            devices: [device],
            applications: [app],
            projects: [project],
            filters: [filter],
            activities: [.app(activity), .task(task)]
        )

        let firstResult = try store.commitImportBatch(batch)
        XCTAssertEqual(firstResult, .committed(batchID: "batch-1", insertedActivities: 2))
        XCTAssertEqual(try store.listProjects(), [project])
        XCTAssertEqual(try store.listFilters(), [filter])
        XCTAssertEqual(try store.listAppActivities(), [activity])
        XCTAssertEqual(try store.listTaskActivities(), [task])
        XCTAssertEqual(try store.importBatchCount(), 1)

        // Direct open session storage (endAt: nil) is supported outside historical ImportBatch commits.
        let openApp = AppActivity(
            id: "act-live",
            deviceID: device.id,
            applicationID: app.id,
            startAt: "2026-05-01T10:00:00Z",
            endAt: nil,
            source: .native
        )
        try store.upsertAppActivity(openApp)
        let storedApps = try store.listAppActivities()
        XCTAssertEqual(storedApps.count, 2)
        XCTAssertNil(storedApps.first(where: { $0.id == "act-live" })?.endAt)

        // Second commit with same (deviceID, source, fileHash) is rejected idempotently.
        let secondBatch = ImportBatch(
            id: "batch-2",
            deviceID: device.id,
            source: .externalExport,
            originTool: "timing",
            fileHash: batch.fileHash,
            importedAt: "2026-05-01T13:00:00Z",
            devices: [device],
            applications: [app],
            activities: [.app(activity)]
        )
        let secondResult = try store.commitImportBatch(secondBatch)
        XCTAssertEqual(secondResult, .alreadyImported(fileHash: batch.fileHash))
        XCTAssertEqual(try store.importBatchCount(), 1)
    }

    func testSQLiteStoreRejectsOpenSessionInHistoricalImportBatch() throws {
        let store = try SQLiteStore(path: ":memory:")
        let device = Device(
            id: "dev-1",
            globalID: "global-1",
            platform: .macos,
            displayName: "Mac",
            lastSeenAt: "2026-05-01T12:00:00Z"
        )
        let app = Application(
            id: "app-1",
            platform: .macos,
            identifier: "com.apple.Safari",
            displayName: "Safari"
        )
        let openActivity = AppActivity(
            id: "act-open-bad",
            deviceID: device.id,
            applicationID: app.id,
            startAt: "2026-05-01T09:00:00Z",
            endAt: nil,
            source: .externalExport
        )
        let batch = ImportBatch(
            id: "batch-open-reject",
            deviceID: device.id,
            source: .externalExport,
            originTool: "timing",
            fileHash: SHA256Hasher.hexDigest(of: "open-row"),
            importedAt: "2026-05-01T12:00:00Z",
            devices: [device],
            applications: [app],
            activities: [.app(openActivity)]
        )

        XCTAssertThrowsError(try store.commitImportBatch(batch)) { error in
            XCTAssertEqual(error as? SQLiteStoreError, .openSessionInHistoricalImport(activityID: "act-open-bad"))
        }
        XCTAssertEqual(try store.importBatchCount(), 0)
        XCTAssertEqual(try store.listAppActivities().count, 0)
    }
}
