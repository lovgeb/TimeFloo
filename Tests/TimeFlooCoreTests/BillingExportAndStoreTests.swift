import Foundation
import XCTest
@testable import TimeFlooCore

final class BillingExportAndStoreTests: XCTestCase {
    private var tempDir: URL!
    private var dbPath: String!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("timefloo-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        dbPath = tempDir.appendingPathComponent("test.sqlite").path
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    private func seedFixtureStore() throws -> SQLiteStore {
        let store = try SQLiteStore(path: dbPath)
        try store.upsertDevice(
            Device(
                id: "dev-mac",
                globalID: "00000000-0000-4000-8000-000000000001",
                platform: .macos,
                displayName: "Work Mac",
                lastSeenAt: "2027-01-01T18:00:00Z"
            )
        )
        try store.upsertApplication(
            Application(
                id: "app-xcode",
                platform: .macos,
                identifier: "com.apple.dt.Xcode",
                displayName: "Xcode"
            )
        )
        try store.upsertProject(
            Project(
                id: "proj-usd",
                title: "Acme iOS App",
                defaultBillingStatus: .billable,
                hourlyRateMinor: 15000, // $150.00/hr
                currencyCode: "USD",
                clientName: "Acme Corp"
            )
        )
        try store.upsertProject(
            Project(
                id: "proj-eur",
                title: "Berlin API",
                defaultBillingStatus: .billable,
                hourlyRateMinor: 12000, // €120.00/hr
                currencyCode: "EUR",
                clientName: "Nordic GmbH"
            )
        )

        // 1.5h app activity inheriting proj-usd (.billable) -> 22500 USD minor
        try store.upsertAppActivity(
            AppActivity(
                id: "act-usd-1",
                deviceID: "dev-mac",
                applicationID: "app-xcode",
                projectID: "proj-usd",
                startAt: "2027-01-01T09:00:00Z",
                endAt: "2027-01-01T10:30:00Z",
                source: .native,
                billingStatus: nil
            )
        )
        // 1.0h task activity explicitly overridden to non_billable on proj-usd -> 0 billable
        try store.upsertTaskActivity(
            TaskActivity(
                id: "task-usd-nonbillable",
                deviceID: "dev-mac",
                projectID: "proj-usd",
                title: "Internal prep",
                startAt: "2027-01-01T10:30:00Z",
                endAt: "2027-01-01T11:30:00Z",
                source: .manual,
                billingStatus: .nonBillable
            )
        )
        // 2.0h task activity on proj-eur inheriting .billable -> 24000 EUR minor
        try store.upsertTaskActivity(
            TaskActivity(
                id: "task-eur-1",
                deviceID: "dev-mac",
                projectID: "proj-eur",
                title: "Schema design",
                startAt: "2027-01-01T13:00:00Z",
                endAt: "2027-01-01T15:00:00Z",
                source: .manual,
                billingStatus: nil
            )
        )
        // Soft-deleted activity must be excluded
        try store.upsertTaskActivity(
            TaskActivity(
                id: "task-deleted",
                deviceID: "dev-mac",
                projectID: "proj-usd",
                title: "Deleted item",
                startAt: "2027-01-01T15:00:00Z",
                endAt: "2027-01-01T16:00:00Z",
                source: .manual,
                billingStatus: .billable,
                isDeleted: true
            )
        )

        return store
    }

    func testSQLiteStoreUsesWALMode() throws {
        let store = try SQLiteStore(path: dbPath)
        XCTAssertEqual(try store.journalMode(), "wal")
    }

    func testMultiCurrencyRollupsNeverBlendCurrencies() throws {
        let store = try seedFixtureStore()
        let report = try store.queryBillingReport()

        XCTAssertEqual(report.entries.count, 3)
        XCTAssertEqual(report.totalDurationSeconds, 5400 + 3600 + 7200)
        XCTAssertEqual(report.totalBillableDurationSeconds, 5400 + 7200)

        XCTAssertEqual(report.currencyTotals.count, 2)
        XCTAssertEqual(
            report.currencyTotals[0],
            CurrencyRollup(currencyCode: "EUR", entryCount: 1, billableDurationSeconds: 7200, billableAmountMinor: 24000)
        )
        XCTAssertEqual(
            report.currencyTotals[1],
            CurrencyRollup(currencyCode: "USD", entryCount: 1, billableDurationSeconds: 5400, billableAmountMinor: 22500)
        )
    }

    func testFilterByBillingStatusUsesInheritedStatus() throws {
        let store = try seedFixtureStore()
        let billableOnly = try store.queryBillingReport(filter: BillingFilter(billingStatus: .billable))
        XCTAssertEqual(billableOnly.entries.map(\.id), ["act-usd-1", "task-eur-1"])

        let nonBillableOnly = try store.queryBillingReport(filter: BillingFilter(billingStatus: .nonBillable))
        XCTAssertEqual(nonBillableOnly.entries.map(\.id), ["task-usd-nonbillable"])
        XCTAssertTrue(nonBillableOnly.currencyTotals.isEmpty)
    }

    func testExportsInCSVJSONAndMarkdownContainBillingAndCurrencyTotals() throws {
        let store = try seedFixtureStore()
        let report = try store.queryBillingReport(filter: BillingFilter(billingStatus: .billable))

        let csv = try BillingExporter.export(report, format: .csv)
        XCTAssertTrue(csv.contains("billing_status,billable_duration_seconds,billable_hours,hourly_rate_minor,billable_amount_minor,currency_code"))
        XCTAssertTrue(csv.contains("currency_total,,,Total (EUR),,,,,,,,7200,2.00,,24000,EUR"))
        XCTAssertTrue(csv.contains("currency_total,,,Total (USD),,,,,,,,5400,1.50,,22500,USD"))

        let jsonStr = try BillingExporter.export(report, format: .json)
        let decodedReport = try JSONDecoder().decode(BillingReport.self, from: Data(jsonStr.utf8))
        XCTAssertEqual(decodedReport.currencyTotals.count, 2)
        XCTAssertEqual(decodedReport.totalBillableDurationSeconds, 12600)

        let markdown = try BillingExporter.export(report, format: .markdown)
        XCTAssertTrue(markdown.contains("## Totals by Currency"))
        XCTAssertTrue(markdown.contains("| EUR | 1 | 7200 | 2.00 | 24000 |"))
        XCTAssertTrue(markdown.contains("| USD | 1 | 5400 | 1.50 | 22500 |"))
    }

    func testBulkUpdateDryRunDoesNotMutateAndApplyMutatesMatchedOnly() throws {
        let store = try seedFixtureStore()
        let filter = BillingFilter(billingStatus: .billable, clientName: "Acme Corp")

        let preview = try store.previewBulkBillingStatusUpdate(filter: filter, targetStatus: .billed)
        XCTAssertTrue(preview.dryRun)
        XCTAssertEqual(preview.matchedCount, 1)
        XCTAssertEqual(preview.updatedCount, 0)
        XCTAssertEqual(preview.items.map(\.id), ["act-usd-1"])

        // Confirm DB was NOT mutated by dry-run
        let afterDryRun = try store.queryBillingReport(filter: BillingFilter(billingStatus: .billed))
        XCTAssertTrue(afterDryRun.entries.isEmpty)

        // Apply update
        let applied = try store.applyBulkBillingStatusUpdate(filter: filter, targetStatus: .billed)
        XCTAssertFalse(applied.dryRun)
        XCTAssertEqual(applied.matchedCount, 1)
        XCTAssertEqual(applied.updatedCount, 1)

        let billedReport = try store.queryBillingReport(filter: BillingFilter(billingStatus: .billed))
        XCTAssertEqual(billedReport.entries.map(\.id), ["act-usd-1"])

        // EUR entry remains billable
        let stillBillable = try store.queryBillingReport(filter: BillingFilter(billingStatus: .billable))
        XCTAssertEqual(stillBillable.entries.map(\.id), ["task-eur-1"])
    }

    func testIdempotentImportBatchIngestion() throws {
        let store = try SQLiteStore(path: dbPath)
        let batch = ImportBatch(
            id: "batch-1",
            deviceID: "ios-1",
            source: .shortcut,
            fileHash: String(repeating: "a", count: 64),
            importedAt: "2027-01-01T12:00:00Z",
            recordCount: 1,
            devices: [
                Device(
                    id: "ios-1",
                    globalID: "00000000-0000-4000-8000-000000000002",
                    platform: .ios,
                    displayName: "iPhone",
                    lastSeenAt: "2027-01-01T12:00:00Z"
                )
            ],
            projects: [
                Project(id: "p-legacy", title: "Shortcut Project")
            ],
            activities: [
                .task(
                    TaskActivity(
                        id: "t-legacy",
                        deviceID: "ios-1",
                        projectID: "p-legacy",
                        title: "Client call",
                        startAt: "2027-01-01T10:00:00Z",
                        endAt: "2027-01-01T10:30:00Z",
                        source: .shortcut,
                        billingStatus: nil
                    )
                )
            ]
        )

        XCTAssertTrue(try store.ingestImportBatch(batch))
        XCTAssertFalse(try store.ingestImportBatch(batch))

        let report = try store.queryBillingReport()
        XCTAssertEqual(report.entries.count, 1)
        XCTAssertNil(report.entries[0].billingStatus)
    }

    func testSQLitePersistsStructuredSpecsOptionalFieldsAndNullableEndAt() throws {
        let store = try SQLiteStore(path: dbPath)
        try store.upsertDevice(
            Device(
                id: "dev-mac",
                globalID: "00000000-0000-4000-8000-000000000003",
                platform: .macos,
                displayName: "Work Mac",
                lastSeenAt: "2027-01-01T18:00:00Z"
            )
        )
        try store.upsertApplication(
            Application(
                id: "app-safari",
                platform: .macos,
                identifier: "com.apple.Safari",
                displayName: "Safari"
            )
        )

        let ruleSpec = RuleSpec(
            predicate: .all([
                .matcher(.stringOp(field: .applicationIdentifier, op: .equals, value: "com.apple.Safari")),
                .matcher(.domainOp(op: .suffix, value: "acme.example"))
            ])
        )
        let project = Project(
            id: "proj-structured",
            title: "Acme Web",
            color: "#2F80ED",
            icon: "code",
            pattern: .crosshatch,
            sortOrder: 1,
            productivityScore: 2,
            ruleSpec: ruleSpec,
            rulePriority: 5,
            defaultBillingStatus: .billable,
            hourlyRateMinor: 18000,
            currencyCode: "USD",
            clientName: "Acme Corp"
        )
        try store.upsertProject(project)

        let filterSpec = FilterSpec(
            predicate: .all([
                .matcher(.isDeleted(value: false)),
                .matcher(.relativeDatePreset(preset: .last7Days, timeZone: "UTC"))
            ])
        )
        let savedFilter = Filter(
            id: "filter-recent",
            title: "Recent Active",
            filterSpec: filterSpec,
            sortOrder: 1
        )
        try store.upsertFilter(savedFilter)

        // Open (in-progress) app activity with endAt == nil
        try store.upsertAppActivity(
            AppActivity(
                id: "act-open",
                deviceID: "dev-mac",
                applicationID: "app-safari",
                domain: "acme.example",
                projectID: "proj-structured",
                projectAssignmentSource: .rule,
                isProjectLocked: true,
                ruleID: "rule-acme",
                startAt: "2027-01-01T16:00:00Z",
                endAt: nil,
                source: .native,
                billingStatus: nil
            )
        )
        // Running manual task timer with endAt == nil and explicit overlapPolicy
        try store.upsertTaskActivity(
            TaskActivity(
                id: "task-running",
                deviceID: "dev-mac",
                projectID: "proj-structured",
                title: "Live debugging",
                startAt: "2027-01-01T16:15:00Z",
                endAt: nil,
                overlapPolicy: .parallelAdditive,
                source: .manual,
                billingStatus: .billable
            )
        )

        let fetchedProjects = try store.fetchProjectsByID()
        XCTAssertEqual(fetchedProjects["proj-structured"], project)

        let fetchedFilters = try store.fetchFiltersByID()
        XCTAssertEqual(fetchedFilters["filter-recent"], savedFilter)

        let report = try store.queryBillingReport()
        XCTAssertEqual(report.entries.count, 2)
        XCTAssertNil(report.entries[0].endAt)
        XCTAssertEqual(report.entries[0].durationSeconds, 0)
        XCTAssertEqual(report.entries[0].billingStatus, .billable)
        XCTAssertNil(report.entries[1].endAt)
        XCTAssertEqual(report.entries[1].durationSeconds, 0)

        // endBefore filter excludes open activities without endAt
        let bounded = try store.queryBillingReport(filter: BillingFilter(endBefore: "2027-01-01T17:00:00Z"))
        XCTAssertTrue(bounded.entries.isEmpty)
    }
}
