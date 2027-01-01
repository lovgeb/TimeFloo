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

    func testImportBatchCodableRoundTripWithExternalExportAndOriginTool() throws {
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
            sortOrder: 0,
            productivityScore: 2,
            ruleSpecJSON: nil,
            rulePriority: 10
        )
        let appActivity = AppActivity(
            id: "act-1",
            deviceID: device.id,
            applicationID: app.id,
            domain: "github.com",
            title: nil,
            path: nil,
            projectID: project.id,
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
            source: .externalExport
        )
        let batch = ImportBatch(
            schemaVersion: "1.0",
            id: "batch-1",
            deviceID: device.id,
            source: .externalExport,
            originTool: "timing",
            fileHash: SHA256Hasher.hexDigest(of: "fixture"),
            importedAt: "2026-05-01T12:00:00Z",
            devices: [device],
            applications: [app],
            projects: [project],
            activities: [.app(appActivity), .task(taskActivity)]
        )

        let data = try JSONEncoder().encode(batch)
        let decoded = try JSONDecoder().decode(ImportBatch.self, from: data)
        XCTAssertEqual(decoded, batch)
        XCTAssertEqual(decoded.schemaVersion, "1.0")
        XCTAssertEqual(decoded.source, .externalExport)
        XCTAssertEqual(decoded.originTool, "timing")
        XCTAssertEqual(decoded.recordCount, 2)
    }

    func testSQLiteStoreUsesWALModeAndDeduplicatesImportBatches() throws {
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
        let activity = AppActivity(
            id: "act-1",
            deviceID: device.id,
            applicationID: app.id,
            domain: "swift.org",
            startAt: "2026-05-01T09:00:00Z",
            endAt: "2026-05-01T09:15:00Z",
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
            activities: [.app(activity)]
        )

        let firstResult = try store.commitImportBatch(batch)
        XCTAssertEqual(firstResult, .committed(batchID: "batch-1", insertedActivities: 1))
        XCTAssertEqual(try store.listAppActivities().count, 1)
        XCTAssertEqual(try store.importBatchCount(), 1)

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
        XCTAssertEqual(try store.listAppActivities().count, 1)
        XCTAssertEqual(try store.importBatchCount(), 1)
    }
}
