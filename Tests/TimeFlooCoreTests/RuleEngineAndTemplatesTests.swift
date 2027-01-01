import Foundation
import XCTest
@testable import TimeFlooCore

final class RuleEngineAndTemplatesTests: XCTestCase {
    func testAllStarterTemplatePacksPassDeadAndShadowedRuleAuditWithZeroErrors() {
        XCTAssertFalse(StarterTemplateCatalog.allPacks.isEmpty)
        for pack in StarterTemplateCatalog.allPacks {
            XCTAssertEqual(pack.schemaVersion, "1.0")
            let report = RuleEngine.audit(projects: pack.projects)
            XCTAssertEqual(
                report.errorCount,
                0,
                "Starter pack '\(pack.id)' failed rule audit: \(report.issues.map(\.message))"
            )
            XCTAssertTrue(report.isClean)
            XCTAssertGreaterThan(report.auditedProjectCount, 0)
            XCTAssertFalse(pack.filters.isEmpty)
        }
    }

    func testRuleEngineDetectsDeadAndShadowedRules() throws {
        let broadRule = try RuleSpec(
            match: .any,
            conditions: [RuleCondition(field: .identifier, op: .prefix, value: "com.jetbrains.")]
        ).toJSONString()
        let shadowedRule = try RuleSpec(
            match: .any,
            conditions: [RuleCondition(field: .identifier, op: .equals, value: "com.jetbrains.intellij")]
        ).toJSONString()
        let deadEmptyRule = try RuleSpec(match: .all, conditions: []).toJSONString()
        let deadContradictionRule = try RuleSpec(
            match: .all,
            conditions: [
                RuleCondition(field: .hostname, op: .equals, value: "github.com"),
                RuleCondition(field: .hostname, op: .equals, value: "gitlab.com"),
            ]
        ).toJSONString()

        let projects = [
            Project(id: "p1", title: "All JetBrains", sortOrder: 0, productivityScore: 2, ruleSpecJSON: broadRule, rulePriority: 10),
            Project(id: "p2", title: "IntelliJ Only", sortOrder: 1, productivityScore: 2, ruleSpecJSON: shadowedRule, rulePriority: 20),
            Project(id: "p3", title: "Empty Rule", sortOrder: 2, productivityScore: 0, ruleSpecJSON: deadEmptyRule, rulePriority: 30),
            Project(id: "p4", title: "Impossible Rule", sortOrder: 3, productivityScore: 0, ruleSpecJSON: deadContradictionRule, rulePriority: 40),
        ]

        let audit = RuleEngine.audit(projects: projects)
        XCTAssertEqual(audit.errorCount, 3)
        XCTAssertTrue(audit.issues.contains { $0.kind == .shadowedRule && $0.projectID == "p2" && $0.shadowedByProjectID == "p1" })
        XCTAssertTrue(audit.issues.contains { $0.kind == .deadRule && $0.projectID == "p3" })
        XCTAssertTrue(audit.issues.contains { $0.kind == .deadRule && $0.projectID == "p4" })
    }

    func testStarterPackDryRunAndCommit() throws {
        let store = try SQLiteStore(path: ":memory:")
        let pack = try XCTUnwrap(StarterTemplateCatalog.pack(withID: "software-engineering"))

        let preview = try store.applyStarterPack(pack, dryRun: true)
        XCTAssertTrue(preview.dryRun)
        XCTAssertEqual(preview.addedProjectCount, pack.projects.count)
        XCTAssertEqual(preview.addedFilterCount, pack.filters.count)
        XCTAssertEqual(preview.auditReport.errorCount, 0)
        XCTAssertEqual(try store.listProjects().count, 0)
        XCTAssertEqual(try store.listFilters().count, 0)

        let committed = try store.applyStarterPack(pack, dryRun: false)
        XCTAssertFalse(committed.dryRun)
        XCTAssertEqual(committed.addedProjectCount, pack.projects.count)
        XCTAssertEqual(try store.listProjects().count, pack.projects.count)
        XCTAssertEqual(try store.listFilters().count, pack.filters.count)

        // Applying the same pack again skips existing projects and filters cleanly.
        let repeatApply = try store.applyStarterPack(pack, dryRun: false)
        XCTAssertEqual(repeatApply.addedProjectCount, 0)
        XCTAssertEqual(repeatApply.skippedProjectCount, pack.projects.count)
        XCTAssertEqual(repeatApply.addedFilterCount, 0)
        XCTAssertEqual(repeatApply.skippedFilterCount, pack.filters.count)
    }
}
