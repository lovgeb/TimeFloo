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
            for project in pack.projects {
                XCTAssertNotNil(project.icon, "Starter project '\(project.id)' should define a semantic icon token")
                XCTAssertNotNil(project.pattern, "Starter project '\(project.id)' should define a non-color pattern")
                if let spec = project.ruleSpec {
                    XCTAssertEqual(spec.schemaVersion, "1.0")
                    XCTAssertLessThanOrEqual(spec.maxDepth(), RuleEngine.maxNestingDepth)
                }
            }
            for filter in pack.filters {
                XCTAssertEqual(filter.filterSpec.schemaVersion, "1.0")
                XCTAssertLessThanOrEqual(filter.filterSpec.maxDepth(), FilterSpec.maxNestingDepth)
            }
        }
    }

    func testRuleEngineEvaluatesRecursivePredicateASTAndEnforcesMaxDepth16() {
        let spec = RuleSpec(
            predicate: .all([
                .any([
                    .matcher(.stringIn(field: .applicationIdentifier, value: ["com.apple.dt.Xcode", "com.apple.Terminal"])),
                    .all([
                        .matcher(.stringOp(field: .applicationIdentifier, op: .equals, value: "com.apple.Safari")),
                        .matcher(.domainOp(op: .suffix, value: "example.dev")),
                    ]),
                ]),
                .not(.matcher(.stringOp(field: .title, op: .contains, value: "Settings", caseSensitive: false))),
                .matcher(.isNull(field: .path, value: true)),
                .matcher(.platformEquals(.macos)),
                .matcher(.sourceIn([.native, .externalExport])),
            ])
        )

        XCTAssertTrue(
            RuleEngine.matches(
                spec: spec,
                applicationIdentifier: "com.apple.Safari",
                domain: "docs.example.dev",
                title: "API Reference",
                path: nil,
                platform: .macos,
                source: .externalExport
            )
        )
        // Negated title rejects match
        XCTAssertFalse(
            RuleEngine.matches(
                spec: spec,
                applicationIdentifier: "com.apple.Safari",
                domain: "docs.example.dev",
                title: "Account Settings",
                path: nil,
                platform: .macos,
                source: .native
            )
        )
        // Non-null path rejects isNull: true
        XCTAssertFalse(
            RuleEngine.matches(
                spec: spec,
                applicationIdentifier: "com.apple.dt.Xcode",
                domain: nil,
                title: "Project",
                path: "/tmp/file.swift",
                platform: .macos,
                source: .native
            )
        )

        // Build depth 16 (allowed) and depth 17 (rejected)
        var nodeDepth16: RuleNode = .matcher(.stringOp(field: .applicationIdentifier, op: .equals, value: "com.apple.Terminal"))
        for _ in 0..<15 {
            nodeDepth16 = .all([nodeDepth16])
        }
        let specDepth16 = RuleSpec(predicate: nodeDepth16)
        XCTAssertEqual(specDepth16.maxDepth(), 16)
        XCTAssertTrue(RuleEngine.matches(spec: specDepth16, applicationIdentifier: "com.apple.Terminal"))

        let specDepth17 = RuleSpec(predicate: .all([nodeDepth16]))
        XCTAssertEqual(specDepth17.maxDepth(), 17)
        XCTAssertFalse(RuleEngine.matches(spec: specDepth17, applicationIdentifier: "com.apple.Terminal"))
    }

    func testRuleEngineDryRunReassignPreservesManualOverridesAndLockedActivities() {
        let app = Application(id: "app-xcode", platform: .macos, identifier: "com.apple.dt.Xcode", displayName: "Xcode")
        let project = Project(
            id: "proj-coding",
            title: "Coding",
            sortOrder: 0,
            productivityScore: 2,
            ruleSpec: RuleSpec(predicate: .matcher(.stringOp(field: .applicationIdentifier, op: .equals, value: "com.apple.dt.Xcode"))),
            rulePriority: 10
        )

        let autoActivity = AppActivity(
            id: "act-auto",
            deviceID: "dev-1",
            applicationID: app.id,
            projectID: nil,
            projectAssignmentSource: .unassigned,
            isProjectLocked: false,
            startAt: "2026-05-01T09:00:00Z",
            endAt: "2026-05-01T09:30:00Z",
            source: .native
        )
        let manualUnassigned = AppActivity(
            id: "act-manual-none",
            deviceID: "dev-1",
            applicationID: app.id,
            projectID: nil,
            projectAssignmentSource: .manual,
            isProjectLocked: false,
            startAt: "2026-05-01T09:30:00Z",
            endAt: "2026-05-01T10:00:00Z",
            source: .native
        )
        let lockedActivity = AppActivity(
            id: "act-locked",
            deviceID: "dev-1",
            applicationID: app.id,
            projectID: "proj-other",
            projectAssignmentSource: .imported,
            isProjectLocked: true,
            startAt: "2026-05-01T10:00:00Z",
            endAt: "2026-05-01T10:30:00Z",
            source: .externalExport
        )

        let defaultChanges = RuleEngine.dryRunReassign(
            activities: [autoActivity, manualUnassigned, lockedActivity],
            applicationsByID: [app.id: app],
            projects: [project]
        )
        XCTAssertEqual(defaultChanges.count, 1)
        XCTAssertEqual(defaultChanges[0].activityID, "act-auto")
        XCTAssertEqual(defaultChanges[0].proposedProjectID, "proj-coding")

        let forcedChanges = RuleEngine.dryRunReassign(
            activities: [autoActivity, manualUnassigned, lockedActivity],
            applicationsByID: [app.id: app],
            projects: [project],
            forceOverrideManual: true
        )
        XCTAssertEqual(forcedChanges.count, 3)
    }

    func testRuleEngineDetectsDeadShadowedAndOverDepthRules() {
        let broadRule = RuleSpec(
            predicate: .matcher(.stringOp(field: .applicationIdentifier, op: .prefix, value: "com.jetbrains."))
        )
        let shadowedRule = RuleSpec(
            predicate: .matcher(.stringOp(field: .applicationIdentifier, op: .equals, value: "com.jetbrains.intellij"))
        )
        let deadEmptyRule = RuleSpec(predicate: .all([]))
        let deadContradictionRule = RuleSpec(
            predicate: .all([
                .matcher(.domainOp(op: .equals, value: "github.com")),
                .matcher(.domainOp(op: .equals, value: "gitlab.com")),
            ])
        )
        var deepNode: RuleNode = .matcher(.domainOp(op: .equals, value: "deep.example.com"))
        for _ in 0..<16 {
            deepNode = .all([deepNode])
        }
        let overDepthRule = RuleSpec(predicate: deepNode)

        let projects = [
            Project(id: "p1", title: "All JetBrains", sortOrder: 0, productivityScore: 2, ruleSpec: broadRule, rulePriority: 10),
            Project(id: "p2", title: "IntelliJ Only", sortOrder: 1, productivityScore: 2, ruleSpec: shadowedRule, rulePriority: 20),
            Project(id: "p3", title: "Empty Rule", sortOrder: 2, productivityScore: 0, ruleSpec: deadEmptyRule, rulePriority: 30),
            Project(id: "p4", title: "Impossible Rule", sortOrder: 3, productivityScore: 0, ruleSpec: deadContradictionRule, rulePriority: 40),
            Project(id: "p5", title: "Too Deep Rule", sortOrder: 4, productivityScore: 0, ruleSpec: overDepthRule, rulePriority: 50),
        ]

        let audit = RuleEngine.audit(projects: projects)
        XCTAssertEqual(audit.errorCount, 4)
        XCTAssertTrue(audit.issues.contains { $0.kind == .shadowedRule && $0.projectID == "p2" && $0.shadowedByProjectID == "p1" })
        XCTAssertTrue(audit.issues.contains { $0.kind == .deadRule && $0.projectID == "p3" })
        XCTAssertTrue(audit.issues.contains { $0.kind == .deadRule && $0.projectID == "p4" })
        XCTAssertTrue(audit.issues.contains { $0.kind == .maxDepthExceeded && $0.projectID == "p5" })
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
        let savedProjects = try store.listProjects()
        let savedFilters = try store.listFilters()
        XCTAssertEqual(savedProjects.count, pack.projects.count)
        XCTAssertEqual(savedFilters.count, pack.filters.count)
        XCTAssertEqual(Set(savedProjects), Set(pack.projects))
        XCTAssertEqual(Set(savedFilters), Set(pack.filters))

        // Applying the same pack again skips existing projects and filters cleanly.
        let repeatApply = try store.applyStarterPack(pack, dryRun: false)
        XCTAssertEqual(repeatApply.addedProjectCount, 0)
        XCTAssertEqual(repeatApply.skippedProjectCount, pack.projects.count)
        XCTAssertEqual(repeatApply.addedFilterCount, 0)
        XCTAssertEqual(repeatApply.skippedFilterCount, pack.filters.count)
    }
}
