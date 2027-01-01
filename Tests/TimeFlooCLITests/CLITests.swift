import Foundation
import XCTest
import TimeFlooCore
@testable import TimeFlooCLILib

final class CLITests: XCTestCase {
    private var tempDir: URL!
    private var dbPath: String!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("timefloo-cli-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        dbPath = tempDir.appendingPathComponent("cli.sqlite").path

        let store = try SQLiteStore(path: dbPath)
        try store.upsertProject(
            Project(
                id: "proj-us",
                title: "US Retainer",
                defaultBillingStatus: .billable,
                hourlyRateMinor: 20000,
                currencyCode: "USD",
                clientName: "US Client"
            )
        )
        try store.upsertProject(
            Project(
                id: "proj-eu",
                title: "EU Retainer",
                defaultBillingStatus: .billable,
                hourlyRateMinor: 10000,
                currencyCode: "EUR",
                clientName: "EU Client"
            )
        )
        try store.upsertTaskActivity(
            TaskActivity(
                id: "t-us-1",
                projectID: "proj-us",
                title: "Consulting session",
                startAt: "2027-01-01T09:00:00Z",
                endAt: "2027-01-01T10:00:00Z",
                source: .manual,
                billingStatus: nil
            )
        )
        try store.upsertTaskActivity(
            TaskActivity(
                id: "t-eu-1",
                projectID: "proj-eu",
                title: "Design review",
                startAt: "2027-01-01T11:00:00Z",
                endAt: "2027-01-01T12:30:00Z",
                source: .manual,
                billingStatus: nil
            )
        )
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testCLIExportCSVJSONAndMarkdown() throws {
        let csvResult = TimeFlooCLIRunner.run(arguments: [
            "export", "--db", dbPath, "--format", "csv", "--billing-status", "billable"
        ])
        XCTAssertEqual(csvResult.exitCode, 0, csvResult.stderr)
        XCTAssertTrue(csvResult.stdout.contains("Total (USD)"))
        XCTAssertTrue(csvResult.stdout.contains("Total (EUR)"))
        XCTAssertTrue(csvResult.stdout.contains(",20000,USD"))
        XCTAssertTrue(csvResult.stdout.contains(",15000,EUR"))

        let jsonResult = TimeFlooCLIRunner.run(arguments: [
            "export", "--db", dbPath, "--format", "json"
        ])
        XCTAssertEqual(jsonResult.exitCode, 0, jsonResult.stderr)
        let report = try JSONDecoder().decode(BillingReport.self, from: Data(jsonResult.stdout.utf8))
        XCTAssertEqual(report.currencyTotals.count, 2)
        XCTAssertEqual(report.currencyTotals[0].currencyCode, "EUR")
        XCTAssertEqual(report.currencyTotals[0].billableAmountMinor, 15000)
        XCTAssertEqual(report.currencyTotals[1].currencyCode, "USD")
        XCTAssertEqual(report.currencyTotals[1].billableAmountMinor, 20000)

        let mdOutPath = tempDir.appendingPathComponent("report.md").path
        let mdResult = TimeFlooCLIRunner.run(arguments: [
            "export", "--db", dbPath, "--format", "markdown", "--output", mdOutPath
        ])
        XCTAssertEqual(mdResult.exitCode, 0, mdResult.stderr)
        let mdContents = try String(contentsOfFile: mdOutPath, encoding: .utf8)
        XCTAssertTrue(mdContents.contains("| EUR | 1 | 5400 | 1.50 | 15000 |"))
        XCTAssertTrue(mdContents.contains("| USD | 1 | 3600 | 1.00 | 20000 |"))
    }

    func testCLIBulkUpdateDryRunPreviewAndApply() throws {
        // Default mode is dry-run (non-mutating)
        let dryRun = TimeFlooCLIRunner.run(arguments: [
            "billing", "update",
            "--db", dbPath,
            "--client", "US Client",
            "--billing-status", "billable",
            "--set-status", "billed",
            "--format", "json"
        ])
        XCTAssertEqual(dryRun.exitCode, 0, dryRun.stderr)
        let dryPreview = try JSONDecoder().decode(BillingUpdatePreview.self, from: Data(dryRun.stdout.utf8))
        XCTAssertTrue(dryPreview.dryRun)
        XCTAssertEqual(dryPreview.matchedCount, 1)
        XCTAssertEqual(dryPreview.updatedCount, 0)
        XCTAssertEqual(dryPreview.items.map(\.id), ["t-us-1"])

        // Verify SQLite was NOT modified
        let checkUnchanged = TimeFlooCLIRunner.run(arguments: [
            "export", "--db", dbPath, "--format", "json", "--billing-status", "billed"
        ])
        XCTAssertEqual(checkUnchanged.exitCode, 0)
        let unchangedReport = try JSONDecoder().decode(BillingReport.self, from: Data(checkUnchanged.stdout.utf8))
        XCTAssertTrue(unchangedReport.entries.isEmpty)

        // Apply update
        let applied = TimeFlooCLIRunner.run(arguments: [
            "billing", "update",
            "--db", dbPath,
            "--client", "US Client",
            "--billing-status", "billable",
            "--set-status", "billed",
            "--apply"
        ])
        XCTAssertEqual(applied.exitCode, 0, applied.stderr)
        XCTAssertTrue(applied.stdout.contains("[APPLIED] Updated 1 of 1 matched activities to 'billed'."))

        // Verify SQLite WAS modified for US Client only
        let checkBilled = TimeFlooCLIRunner.run(arguments: [
            "export", "--db", dbPath, "--format", "json", "--billing-status", "billed"
        ])
        XCTAssertEqual(checkBilled.exitCode, 0)
        let billedReport = try JSONDecoder().decode(BillingReport.self, from: Data(checkBilled.stdout.utf8))
        XCTAssertEqual(billedReport.entries.map(\.id), ["t-us-1"])
    }
}
