import Foundation
import XCTest
@testable import TimeFlooCore

final class CLIIntegrationTests: XCTestCase {
    private func locateCLIBinary() throws -> URL {
        let testBinaryURL = URL(fileURLWithPath: CommandLine.arguments[0])
        let productsDir = testBinaryURL.deletingLastPathComponent()
        let directCandidate = productsDir.appendingPathComponent("timefloo")
        if FileManager.default.isExecutableFile(atPath: directCandidate.path) {
            return directCandidate
        }
        // macOS XCTest bundles live in <build>/TimeFlooCoreTests.xctest/Contents/MacOS/
        var cursor = productsDir
        for _ in 0..<5 {
            cursor.deleteLastPathComponent()
            let candidate = cursor.appendingPathComponent("timefloo")
            if FileManager.default.isExecutableFile(atPath: candidate.path) {
                return candidate
            }
        }
        throw XCTSkip("Could not locate compiled 'timefloo' CLI binary next to test runner.")
    }

    private func runCLI(_ arguments: [String]) throws -> (exitCode: Int32, stdout: String, stderr: String) {
        let binary = try locateCLIBinary()
        let process = Process()
        process.executableURL = binary
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        try process.run()
        process.waitUntilExit()

        let outData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        return (
            process.terminationStatus,
            String(decoding: outData, as: UTF8.self),
            String(decoding: errData, as: UTF8.self)
        )
    }

    func testEndToEndCLITemplatesAndTimingImport() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("timefloo-cli-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbPath = tempDir.appendingPathComponent("fixture.sqlite").path
        let csvPath = tempDir.appendingPathComponent("timing-export.csv").path
        let csvContent = """
        Type,Start Date,End Date,Project,Application,Bundle Identifier,URL,Title,Path,Notes
        App Activity,2026-05-01T09:00:00Z,2026-05-01T09:30:00Z,"Engineering > API",Safari,com.apple.Safari,"https://github.com/lovgeb/TimeFloo?tab=code","Private Title","/tmp/file.swift",
        Task,2026-05-01T09:30:00Z,2026-05-01T10:00:00Z,"Engineering > API",,,,Design Sync,,"Reviewed schema"
        """
        try csvContent.write(toFile: csvPath, atomically: true, encoding: .utf8)

        // 1. templates list --json
        let listRes = try runCLI(["templates", "list", "--json"])
        XCTAssertEqual(listRes.exitCode, 0, listRes.stderr)
        XCTAssertTrue(listRes.stdout.contains("software-engineering"))
        XCTAssertTrue(listRes.stdout.contains("client-consulting"))

        // 2. templates init --dry-run
        let initDry = try runCLI(["templates", "init", "software-engineering", "--db", dbPath, "--dry-run", "--json"])
        XCTAssertEqual(initDry.exitCode, 0, initDry.stderr)
        let dryReport = try JSONDecoder().decode(StarterPackApplyReport.self, from: Data(initDry.stdout.utf8))
        XCTAssertTrue(dryReport.dryRun)
        XCTAssertEqual(dryReport.auditReport.errorCount, 0)
        XCTAssertEqual(try SQLiteStore(path: dbPath).listProjects().count, 0)

        // 3. templates init (commit)
        let initCommit = try runCLI(["templates", "init", "software-engineering", "--db", dbPath, "--json"])
        XCTAssertEqual(initCommit.exitCode, 0, initCommit.stderr)
        let commitReport = try JSONDecoder().decode(StarterPackApplyReport.self, from: Data(initCommit.stdout.utf8))
        XCTAssertFalse(commitReport.dryRun)
        XCTAssertEqual(try SQLiteStore(path: dbPath).listProjects().count, commitReport.addedProjectCount)

        // 4. import timing --dry-run
        let importDry = try runCLI(["import", "timing", csvPath, "--db", dbPath, "--dry-run", "--json"])
        XCTAssertEqual(importDry.exitCode, 0, importDry.stderr)
        let importDryReport = try JSONDecoder().decode(TimingImportReport.self, from: Data(importDry.stdout.utf8))
        XCTAssertTrue(importDryReport.dryRun)
        XCTAssertFalse(importDryReport.alreadyImported)
        XCTAssertEqual(importDryReport.appActivityCount, 1)
        XCTAssertEqual(importDryReport.taskActivityCount, 1)
        XCTAssertEqual(importDryReport.sanitization.strippedURLCount, 1)
        XCTAssertEqual(importDryReport.sanitization.strippedTitleCount, 1)
        XCTAssertEqual(importDryReport.sanitization.strippedPathCount, 1)
        XCTAssertEqual(try SQLiteStore(path: dbPath).listAppActivities().count, 0)

        // 5. import timing (commit)
        let importCommit = try runCLI(["import", "timing", csvPath, "--db", dbPath, "--json"])
        XCTAssertEqual(importCommit.exitCode, 0, importCommit.stderr)
        let importCommitReport = try JSONDecoder().decode(TimingImportReport.self, from: Data(importCommit.stdout.utf8))
        XCTAssertFalse(importCommitReport.dryRun)
        XCTAssertFalse(importCommitReport.alreadyImported)
        let store = try SQLiteStore(path: dbPath)
        let savedApps = try store.listAppActivities()
        let savedTasks = try store.listTaskActivities()
        XCTAssertEqual(savedApps.count, 1)
        XCTAssertEqual(savedApps[0].domain, "github.com")
        XCTAssertNil(savedApps[0].title)
        XCTAssertNil(savedApps[0].path)
        XCTAssertEqual(savedTasks.count, 1)
        XCTAssertEqual(savedTasks[0].title, "Design Sync")

        // 6. Repeat import timing is idempotently skipped
        let importRepeat = try runCLI(["import", "timing", csvPath, "--db", dbPath, "--json"])
        XCTAssertEqual(importRepeat.exitCode, 0, importRepeat.stderr)
        let repeatReport = try JSONDecoder().decode(TimingImportReport.self, from: Data(importRepeat.stdout.utf8))
        XCTAssertTrue(repeatReport.alreadyImported)
        XCTAssertEqual(try store.listAppActivities().count, 1)
        XCTAssertEqual(try store.listTaskActivities().count, 1)
    }
}
