import Foundation
import XCTest
@testable import TimeFlooCore

final class SchemaCodableTests: XCTestCase {
    private let encoder: JSONEncoder = {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        return enc
    }()
    private let decoder = JSONDecoder()

    func testProjectRoundTripWithBillingFieldsAndStructuredRuleSpec() throws {
        let ruleSpec = RuleSpec(
            predicate: .all([
                .matcher(.domainOp(op: .suffix, value: "acme.example")),
                .matcher(.platformEquals(value: .macos))
            ])
        )
        let project = Project(
            id: "proj-acme",
            parentID: nil,
            title: "Acme Consulting",
            color: "#3366FF",
            icon: "briefcase",
            pattern: .diagonal,
            sortOrder: 1,
            productivityScore: 2,
            ruleSpec: ruleSpec,
            rulePriority: 10,
            defaultBillingStatus: .billable,
            hourlyRateMinor: 15000,
            currencyCode: "USD",
            clientName: "Acme Corp"
        )

        let data = try encoder.encode(project)
        let decoded = try decoder.decode(Project.self, from: data)
        XCTAssertEqual(decoded, project)
        XCTAssertEqual(decoded.icon, "briefcase")
        XCTAssertEqual(decoded.pattern, .diagonal)
        XCTAssertEqual(decoded.ruleSpec, ruleSpec)
        XCTAssertEqual(decoded.defaultBillingStatus, .billable)
        XCTAssertEqual(decoded.hourlyRateMinor, 15000)
        XCTAssertEqual(decoded.currencyCode, "USD")
        XCTAssertEqual(decoded.clientName, "Acme Corp")
    }

    func testLegacyProjectWithoutBillingFieldsDecodesAsNil() throws {
        let json = """
        {
          "id": "proj-legacy",
          "title": "Internal Ops",
          "sortOrder": 0,
          "productivityScore": 1,
          "rulePriority": 5
        }
        """
        let decoded = try decoder.decode(Project.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.id, "proj-legacy")
        XCTAssertNil(decoded.defaultBillingStatus)
        XCTAssertNil(decoded.hourlyRateMinor)
        XCTAssertNil(decoded.currencyCode)
        XCTAssertNil(decoded.clientName)
    }

    func testAppAndTaskActivityRoundTripAndLegacyDecoding() throws {
        let appActivity = AppActivity(
            id: "app-act-1",
            deviceID: "dev-1",
            applicationID: "app-xcode",
            domain: nil,
            title: nil,
            path: nil,
            projectID: "proj-acme",
            startAt: "2027-01-01T09:00:00Z",
            endAt: "2027-01-01T10:30:00Z",
            source: .native,
            billingStatus: .billed,
            isDeleted: false
        )
        let taskActivity = TaskActivity(
            id: "task-act-1",
            deviceID: "dev-1",
            projectID: "proj-acme",
            title: "Architecture review",
            notes: "Q1 planning",
            startAt: "2027-01-01T11:00:00Z",
            endAt: "2027-01-01T12:00:00Z",
            source: .manual,
            billingStatus: .paid,
            isDeleted: false
        )

        let decodedApp = try decoder.decode(AppActivity.self, from: encoder.encode(appActivity))
        let decodedTask = try decoder.decode(TaskActivity.self, from: encoder.encode(taskActivity))
        XCTAssertEqual(decodedApp, appActivity)
        XCTAssertEqual(decodedTask, taskActivity)

        let legacyTaskJSON = """
        {
          "kind": "task_activity",
          "id": "task-legacy",
          "title": "Legacy shortcut entry",
          "startAt": "2027-01-01T13:00:00Z",
          "endAt": "2027-01-01T14:00:00Z",
          "source": "shortcut",
          "isDeleted": false
        }
        """
        let decodedLegacy = try decoder.decode(ActivitySession.self, from: Data(legacyTaskJSON.utf8))
        guard case .task(let legacyTask) = decodedLegacy else {
            return XCTFail("Expected TaskActivity")
        }
        XCTAssertNil(legacyTask.billingStatus)
    }

    func testDailyEntryRoundTripWithAndWithoutBillingFields() throws {
        let entry = DailyEntry(
            application: nil,
            domain: "client.example",
            projectID: "proj-acme",
            categoryHint: "Development",
            durationSeconds: 5400,
            sessionCount: 2,
            billingStatus: .billable,
            billableDurationSeconds: 5400,
            billableAmountMinor: 22500,
            currencyCode: "USD"
        )
        let decoded = try decoder.decode(DailyEntry.self, from: encoder.encode(entry))
        XCTAssertEqual(decoded, entry)

        let legacyJSON = """
        {
          "durationSeconds": 1800
        }
        """
        let legacyDecoded = try decoder.decode(DailyEntry.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(legacyDecoded.durationSeconds, 1800)
        XCTAssertNil(legacyDecoded.billingStatus)
        XCTAssertNil(legacyDecoded.billableDurationSeconds)
        XCTAssertNil(legacyDecoded.billableAmountMinor)
        XCTAssertNil(legacyDecoded.currencyCode)
    }

    func testProjectDefaultBillingInheritanceAndOverride() {
        let billableProject = Project(
            id: "proj-client",
            title: "Client A",
            defaultBillingStatus: .billable,
            hourlyRateMinor: 12000,
            currencyCode: "EUR",
            clientName: "Client A GmbH"
        )
        let unconfiguredProject = Project(
            id: "proj-internal",
            title: "Internal",
            defaultBillingStatus: nil
        )

        let inheritedApp = AppActivity(
            id: "a1",
            deviceID: "d1",
            applicationID: "xcode",
            projectID: billableProject.id,
            startAt: "2027-01-01T09:00:00Z",
            endAt: "2027-01-01T10:00:00Z",
            source: .native,
            billingStatus: nil
        )
        XCTAssertEqual(inheritedApp.effectiveBillingStatus(project: billableProject), .billable)

        let overriddenTask = TaskActivity(
            id: "t1",
            projectID: billableProject.id,
            title: "Pro-bono sync",
            startAt: "2027-01-01T10:00:00Z",
            endAt: "2027-01-01T11:00:00Z",
            source: .manual,
            billingStatus: .nonBillable
        )
        XCTAssertEqual(overriddenTask.effectiveBillingStatus(project: billableProject), .nonBillable)

        let unconfiguredTask = TaskActivity(
            id: "t2",
            projectID: unconfiguredProject.id,
            title: "Admin",
            startAt: "2027-01-01T11:00:00Z",
            endAt: "2027-01-01T12:00:00Z",
            source: .manual,
            billingStatus: nil
        )
        XCTAssertNil(unconfiguredTask.effectiveBillingStatus(project: unconfiguredProject))
        XCTAssertNil(unconfiguredTask.effectiveBillingStatus(project: nil))
    }

    func testLegacyImportBatchWithoutBillingFieldsDecodesCleanly() throws {
        let json = """
        {
          "schemaVersion": "1.0",
          "id": "batch-legacy-1",
          "deviceID": "ios-1",
          "source": "shortcut",
          "fileHash": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
          "importedAt": "2027-01-01T12:00:00Z",
          "recordCount": 1,
          "projects": [
            {
              "id": "proj-1",
              "title": "Mobile Work",
              "sortOrder": 0,
              "productivityScore": 1,
              "rulePriority": 0
            }
          ],
          "activities": [
            {
              "kind": "task_activity",
              "id": "task-1",
              "projectID": "proj-1",
              "title": "Call",
              "startAt": "2027-01-01T08:00:00Z",
              "endAt": "2027-01-01T08:30:00Z",
              "source": "shortcut",
              "isDeleted": false
            }
          ]
        }
        """
        let batch = try decoder.decode(ImportBatch.self, from: Data(json.utf8))
        XCTAssertEqual(batch.schemaVersion, "1.0")
        XCTAssertEqual(batch.projects.count, 1)
        XCTAssertNil(batch.projects[0].defaultBillingStatus)
        XCTAssertEqual(batch.activities.count, 1)
    }

    func testNullableEndAtEncodesExplicitNullForSchemaCompliance() throws {
        let openApp = AppActivity(
            id: "app-open-1",
            deviceID: "dev-1",
            applicationID: "app-xcode",
            projectID: "proj-1",
            projectAssignmentSource: .manual,
            isProjectLocked: true,
            ruleID: nil,
            startAt: "2027-01-01T09:00:00Z",
            endAt: nil,
            source: .native,
            billingStatus: .billable
        )
        let appData = try encoder.encode(openApp)
        let appJSON = String(decoding: appData, as: UTF8.self)
        XCTAssertTrue(appJSON.contains("\"endAt\":null"), "Expected explicit null endAt in \(appJSON)")
        XCTAssertEqual(try decoder.decode(AppActivity.self, from: appData), openApp)

        let openTask = TaskActivity(
            id: "task-open-1",
            deviceID: "dev-1",
            projectID: "proj-1",
            title: "Running timer",
            startAt: "2027-01-01T10:00:00Z",
            endAt: nil,
            overlapPolicy: .overrideAuto,
            source: .manual,
            billingStatus: .billable
        )
        let taskData = try encoder.encode(openTask)
        let taskJSON = String(decoding: taskData, as: UTF8.self)
        XCTAssertTrue(taskJSON.contains("\"endAt\":null"), "Expected explicit null endAt in \(taskJSON)")
        XCTAssertEqual(try decoder.decode(TaskActivity.self, from: taskData), openTask)
    }

    func testDecodeOfficialSchemaV1ValidFixtures() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let validDir = repoRoot.appendingPathComponent("schema/v1/fixtures/valid", isDirectory: true)

        // Project with structured RuleSpec
        let projectRuleData = try Data(contentsOf: validDir.appendingPathComponent("project-with-rule-spec.json"))
        let projectWithRule = try decoder.decode(Project.self, from: projectRuleData)
        XCTAssertNotNil(projectWithRule.ruleSpec)
        XCTAssertEqual(try decoder.decode(Project.self, from: encoder.encode(projectWithRule)), projectWithRule)

        // Project with billing fields + icon + pattern + RuleSpec
        let projectBillingData = try Data(contentsOf: validDir.appendingPathComponent("project-billing-fields.json"))
        let projectWithBilling = try decoder.decode(Project.self, from: projectBillingData)
        XCTAssertEqual(projectWithBilling.icon, "briefcase")
        XCTAssertEqual(projectWithBilling.pattern, .solid)
        XCTAssertEqual(projectWithBilling.defaultBillingStatus, .billable)
        XCTAssertEqual(projectWithBilling.hourlyRateMinor, 15000)
        XCTAssertEqual(projectWithBilling.currencyCode, "USD")
        XCTAssertEqual(projectWithBilling.clientName, "Acme Corp")

        // Filter with structured FilterSpec
        let filterData = try Data(contentsOf: validDir.appendingPathComponent("filter-with-filter-spec.json"))
        let filter = try decoder.decode(Filter.self, from: filterData)
        XCTAssertEqual(filter.filterSpec.schemaVersion, "1.0")
        XCTAssertEqual(try decoder.decode(Filter.self, from: encoder.encode(filter)), filter)

        // AppActivity with projectAssignmentSource / isProjectLocked / ruleID / billingStatus
        let appBillingData = try Data(contentsOf: validDir.appendingPathComponent("activity-session.app-activity-billing.json"))
        let appSession = try decoder.decode(ActivitySession.self, from: appBillingData)
        guard case .app(let appAct) = appSession else {
            return XCTFail("Expected AppActivity")
        }
        XCTAssertEqual(appAct.projectAssignmentSource, .rule)
        XCTAssertEqual(appAct.isProjectLocked, false)
        XCTAssertEqual(appAct.ruleID, "rule-acme-domain")
        XCTAssertEqual(appAct.billingStatus, .billed)

        // TaskActivity with overlapPolicy & billingStatus
        let taskBillingData = try Data(contentsOf: validDir.appendingPathComponent("activity-session.task-activity-billing.json"))
        let taskSession = try decoder.decode(ActivitySession.self, from: taskBillingData)
        guard case .task(let taskAct) = taskSession else {
            return XCTFail("Expected TaskActivity")
        }
        XCTAssertEqual(taskAct.overlapPolicy, .overrideAuto)
        XCTAssertEqual(taskAct.billingStatus, .paid)

        // DailyUsageSummary with OCR metadata & reviewStatus
        let ocrData = try Data(contentsOf: validDir.appendingPathComponent("daily-summary.ocr-metadata.json"))
        let ocrSummary = try decoder.decode(DailyUsageSummary.self, from: ocrData)
        XCTAssertNotNil(ocrSummary.reviewStatus)
        XCTAssertNotNil(ocrSummary.ocrMetadata)
        XCTAssertEqual(try decoder.decode(DailyUsageSummary.self, from: encoder.encode(ocrSummary)), ocrSummary)

        // DailyUsageSummary with reconciliationMode, overlapAdjustedSeconds, and billing fields
        let billingSummaryData = try Data(contentsOf: validDir.appendingPathComponent("daily-summary.billing-fields.json"))
        let billingSummary = try decoder.decode(DailyUsageSummary.self, from: billingSummaryData)
        XCTAssertEqual(billingSummary.reconciliationMode, .taskPrecedenceUnion)
        XCTAssertEqual(billingSummary.overlapAdjustedSeconds, 0)
        XCTAssertEqual(billingSummary.reviewStatus, .verified)
        XCTAssertEqual(billingSummary.entries.count, 5)

        // ImportBatch with replacementMode and supersedesBatchID
        let replaceBatchData = try Data(contentsOf: validDir.appendingPathComponent("import-batch.replace-by-day.json"))
        let replaceBatch = try decoder.decode(ImportBatch.self, from: replaceBatchData)
        XCTAssertEqual(replaceBatch.replacementMode, .replaceByDay)
        XCTAssertNotNil(replaceBatch.supersedesBatchID)
        XCTAssertEqual(try decoder.decode(ImportBatch.self, from: encoder.encode(replaceBatch)), replaceBatch)
    }
}
