import Foundation
import XCTest
@testable import TimeFlooCore

final class TimingImporterTests: XCTestCase {
    private let sampleTimingJSON = """
    {
      "entries": [
        {
          "type": "App Activity",
          "startDate": "2026-05-01T09:00:00Z",
          "endDate": "2026-05-01T09:30:00Z",
          "project": "Engineering > Backend > API",
          "projectColor": "#2563EB",
          "productivityScore": 2,
          "application": "Safari",
          "bundleIdentifier": "com.apple.Safari",
          "url": "https://user:secret@github.com:443/lovgeb/TimeFloo/pulls?token=abc#diff",
          "title": "PR #42 - Confidential Repo",
          "path": "/workspace/work/secret.swift"
        },
        {
          "type": "Task",
          "startDate": "2026-05-01T10:00:00Z",
          "duration": 1800,
          "project": ["Engineering", "Backend"],
          "title": "Sprint Planning",
          "notes": "Q2 milestone review"
        }
      ]
    }
    """

    private let sampleTimingCSV = """
    Type,Start Date,End Date,Project,Application,Bundle Identifier,URL,Title,Path,Notes
    App Activity,2026-05-02 08:00:00,2026-05-02 08:45:00,"Client Delivery ▸ Acme Corp",Xcode,com.apple.dt.Xcode,,"Main.swift — Acme","/tmp/Acme/Main.swift",
    App Activity,2026-05-02 08:45:00,2026-05-02 09:00:00,"Client Delivery ▸ Acme Corp",Safari,com.apple.Safari,"https://docs.swift.org/swift-book/documentation?ref=nav","Swift Docs",,
    Time Entry,2026-05-02 09:00:00,2026-05-02 09:30:00,"Client Delivery ▸ Acme Corp",,,,Client Kickoff,,"Discussed deliverables"
    """

    func testParseTimingJSONReconstructsHierarchySeparatesActivitiesAndSanitizesByDefault() throws {
        let data = Data(sampleTimingJSON.utf8)
        let (batch, stats) = try TimingExportImporter.parse(
            data: data,
            format: .json,
            deviceID: "mac-studio",
            importedAt: "2026-05-03T00:00:00Z"
        )

        XCTAssertEqual(batch.schemaVersion, "1.0")
        XCTAssertEqual(batch.source, .externalExport)
        XCTAssertEqual(batch.originTool, "timing")
        XCTAssertEqual(batch.fileHash, SHA256Hasher.hexDigest(of: data))
        XCTAssertEqual(batch.recordCount, 2)

        // 3 hierarchical projects: Engineering -> Backend -> API
        XCTAssertEqual(batch.projects.count, 3)
        let eng = try XCTUnwrap(batch.projects.first { $0.title == "Engineering" })
        let backend = try XCTUnwrap(batch.projects.first { $0.title == "Backend" })
        let api = try XCTUnwrap(batch.projects.first { $0.title == "API" })
        XCTAssertNil(eng.parentID)
        XCTAssertEqual(backend.parentID, eng.id)
        XCTAssertEqual(api.parentID, backend.id)
        XCTAssertEqual(api.color, "#2563EB")
        XCTAssertEqual(api.productivityScore, 2)

        // Separation of AppActivity and TaskActivity
        XCTAssertEqual(batch.activities.count, 2)
        guard case .app(let appAct) = batch.activities[0] else {
            return XCTFail("Expected first activity to be AppActivity")
        }
        guard case .task(let taskAct) = batch.activities[1] else {
            return XCTFail("Expected second activity to be TaskActivity")
        }

        // Default privacy sanitization: hostname only, title and path stripped
        XCTAssertEqual(appAct.domain, "github.com")
        XCTAssertNil(appAct.title)
        XCTAssertNil(appAct.path)
        XCTAssertEqual(appAct.projectID, api.id)
        XCTAssertEqual(appAct.projectAssignmentSource, .imported)
        XCTAssertFalse(appAct.isProjectLocked)
        XCTAssertNil(appAct.ruleID)
        XCTAssertEqual(appAct.source, .externalExport)
        XCTAssertEqual(stats.strippedURLCount, 1)
        XCTAssertEqual(stats.strippedTitleCount, 1)
        XCTAssertEqual(stats.strippedPathCount, 1)

        // Manual TaskActivity preserves task title & notes and resolves duration -> endAt
        XCTAssertEqual(taskAct.title, "Sprint Planning")
        XCTAssertEqual(taskAct.notes, "Q2 milestone review")
        XCTAssertEqual(taskAct.projectID, backend.id)
        XCTAssertEqual(taskAct.startAt, "2026-05-01T10:00:00Z")
        XCTAssertEqual(taskAct.endAt, "2026-05-01T10:30:00Z")
        XCTAssertEqual(taskAct.overlapPolicy, .overrideAuto)
        XCTAssertEqual(taskAct.source, .externalExport)
        XCTAssertEqual(batch.replacementMode, .append)
        XCTAssertNil(batch.supersedesBatchID)
    }

    func testRejectsHistoricalTimingRowMissingEndDateAndDuration() {
        let openJSON = """
        {
          "entries": [
            {
              "type": "App Activity",
              "startDate": "2026-05-01T09:00:00Z",
              "endDate": null,
              "application": "Safari",
              "bundleIdentifier": "com.apple.Safari"
            }
          ]
        }
        """
        XCTAssertThrowsError(try TimingExportImporter.parse(data: Data(openJSON.utf8), format: .json)) { error in
            XCTAssertEqual(error as? TimingImportError, .missingRequiredField("endDate or duration"))
        }
    }

    func testOptInPrivacyFlagsPreserveTitlesAndPathsWhileStillKeepingHostnameOnlyDomain() throws {
        let data = Data(sampleTimingJSON.utf8)
        let (batch, stats) = try TimingExportImporter.parse(
            data: data,
            format: .json,
            privacyOptions: ImportPrivacyOptions(includeTitles: true, includePaths: true)
        )

        guard case .app(let appAct) = batch.activities[0] else {
            return XCTFail("Expected AppActivity")
        }
        XCTAssertEqual(appAct.domain, "github.com")
        XCTAssertEqual(appAct.title, "PR #42 - Confidential Repo")
        XCTAssertEqual(appAct.path, "/workspace/work/secret.swift")
        XCTAssertEqual(stats.strippedURLCount, 1)
        XCTAssertEqual(stats.strippedTitleCount, 0)
        XCTAssertEqual(stats.strippedPathCount, 0)
    }

    func testParseTimingCSVReconstructsHierarchyAndSeparatesActivities() throws {
        let data = Data(sampleTimingCSV.utf8)
        let (batch, stats) = try TimingExportImporter.parse(data: data, format: .csv)

        XCTAssertEqual(batch.source, .externalExport)
        XCTAssertEqual(batch.originTool, "timing")
        XCTAssertEqual(batch.projects.count, 2)
        XCTAssertEqual(batch.applications.count, 2)

        let appActivities = batch.activities.compactMap { record -> AppActivity? in
            if case .app(let a) = record { return a }
            return nil
        }
        let taskActivities = batch.activities.compactMap { record -> TaskActivity? in
            if case .task(let t) = record { return t }
            return nil
        }
        XCTAssertEqual(appActivities.count, 2)
        XCTAssertEqual(taskActivities.count, 1)

        XCTAssertNil(appActivities[0].title)
        XCTAssertNil(appActivities[0].path)
        XCTAssertEqual(appActivities[1].domain, "docs.swift.org")
        XCTAssertNil(appActivities[1].title)
        XCTAssertEqual(taskActivities[0].title, "Client Kickoff")
        XCTAssertEqual(taskActivities[0].notes, "Discussed deliverables")

        XCTAssertEqual(stats.strippedURLCount, 1)
        XCTAssertEqual(stats.strippedTitleCount, 2)
        XCTAssertEqual(stats.strippedPathCount, 1)
    }

    func testDryRunLeavesStoreUnchangedAndRepeatImportIsIdempotent() throws {
        let store = try SQLiteStore(path: ":memory:")
        let data = Data(sampleTimingJSON.utf8)

        let preview = try TimingExportImporter.runImport(
            data: data,
            format: .json,
            store: store,
            deviceID: "dev-local",
            dryRun: true
        )
        XCTAssertTrue(preview.dryRun)
        XCTAssertFalse(preview.alreadyImported)
        XCTAssertEqual(preview.projectCount, 3)
        XCTAssertEqual(preview.appActivityCount, 1)
        XCTAssertEqual(preview.taskActivityCount, 1)
        XCTAssertEqual(try store.listProjects().count, 0)
        XCTAssertEqual(try store.listAppActivities().count, 0)
        XCTAssertEqual(try store.listTaskActivities().count, 0)
        XCTAssertEqual(try store.importBatchCount(), 0)

        let commit1 = try TimingExportImporter.runImport(
            data: data,
            format: .json,
            store: store,
            deviceID: "dev-local",
            dryRun: false
        )
        XCTAssertFalse(commit1.dryRun)
        XCTAssertFalse(commit1.alreadyImported)
        XCTAssertEqual(try store.listProjects().count, 3)
        XCTAssertEqual(try store.listAppActivities().count, 1)
        XCTAssertEqual(try store.listTaskActivities().count, 1)
        XCTAssertEqual(try store.importBatchCount(), 1)

        // Repeat import of identical file produces zero duplicates.
        let commit2 = try TimingExportImporter.runImport(
            data: data,
            format: .json,
            store: store,
            deviceID: "dev-local",
            dryRun: false
        )
        XCTAssertTrue(commit2.alreadyImported)
        XCTAssertEqual(try store.listAppActivities().count, 1)
        XCTAssertEqual(try store.listTaskActivities().count, 1)
        XCTAssertEqual(try store.importBatchCount(), 1)
    }
}
