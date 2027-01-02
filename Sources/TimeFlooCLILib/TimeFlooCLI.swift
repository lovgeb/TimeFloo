import Foundation
import TimeFlooCore

public struct CLIExecutionResult: Equatable, Sendable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String

    public init(exitCode: Int32, stdout: String = "", stderr: String = "") {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }
}

private enum CLIError: Error, LocalizedError {
    case usage(String)
    case runtime(String)

    var errorDescription: String? {
        switch self {
        case .usage(let msg): return msg
        case .runtime(let msg): return msg
        }
    }
}

private struct TemplateSummaryDTO: Codable {
    let id: String
    let name: String
    let packVersion: String
    let schemaVersion: String
    let summary: String
    let projectCount: Int
    let filterCount: Int
    let projectHierarchy: [String]
}

public enum TimeFlooCLIRunner {
    public static func run(arguments args: [String]) -> CLIExecutionResult {
        if args.isEmpty || args[0] == "--help" || args[0] == "-h" || args[0] == "help" {
            return CLIExecutionResult(exitCode: 0, stdout: usageText() + "\n", stderr: "")
        }

        do {
            let output: String
            switch args[0] {
            case "templates":
                guard args.count >= 2 else {
                    throw CLIError.usage("Missing subcommand for 'templates'. Expected 'list' or 'init'.")
                }
                switch args[1] {
                case "list":
                    output = try runTemplatesList(args: Array(args.dropFirst(2)))
                case "init":
                    output = try runTemplatesInit(args: Array(args.dropFirst(2)))
                default:
                    throw CLIError.usage("Unknown templates subcommand '\(args[1])'. Expected 'list' or 'init'.")
                }
            case "import":
                guard args.count >= 2 else {
                    throw CLIError.usage("Missing subcommand for 'import'. Expected 'timing'.")
                }
                switch args[1] {
                case "timing":
                    output = try runImportTiming(args: Array(args.dropFirst(2)))
                default:
                    throw CLIError.usage("Unknown import subcommand '\(args[1])'. Expected 'timing'.")
                }
            case "export":
                return BillingCLI.runExport(Array(args.dropFirst()))
            case "billing":
                guard args.count >= 2 else {
                    throw CLIError.usage("Missing subcommand for 'billing'. Expected 'update'.")
                }
                switch args[1] {
                case "update":
                    return BillingCLI.runBillingUpdate(Array(args.dropFirst(2)))
                default:
                    throw CLIError.usage("Unknown billing subcommand '\(args[1])'. Expected 'update'.")
                }
            default:
                throw CLIError.usage("Unknown command '\(args[0])'.")
            }
            return CLIExecutionResult(exitCode: 0, stdout: output + "\n", stderr: "")
        } catch {
            return CLIExecutionResult(exitCode: 1, stdout: "", stderr: "Error: \(error.localizedDescription)\n")
        }
    }

    private static func usageText() -> String {
        """
        TimeFloo CLI (Phase 1)

        USAGE:
          timefloo templates list [--json]
          timefloo templates init <pack-id> --db <sqlite-path> [--dry-run] [--json]
          timefloo import timing <file-path> --db <sqlite-path> [--format auto|json|csv] [--device-id <id>] [--dry-run] [--include-titles] [--include-paths] [--json]
          timefloo export --db <path> [--format <csv|json|markdown>] [--billing-status <status>] [--project <id>] [--client <name>] [--from <iso8601>] [--to <iso8601>] [--output <path>]
          timefloo billing update --db <path> --set-status <status> [--billing-status <status>] [--project <id>] [--client <name>] [--from <iso8601>] [--to <iso8601>] [--dry-run | --apply] [--format <text|json>]
          timefloo --help

        Billing statuses:
          undetermined, non_billable, billable, billed, paid
        """
    }

    private static func encodePrettyJSON<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(value)
        return String(decoding: data, as: UTF8.self)
    }

    private static func runTemplatesList(args: [String]) throws -> String {
        let asJSON = args.contains("--json")
        let summaries = StarterTemplateCatalog.allPacks.map { pack in
            TemplateSummaryDTO(
                id: pack.id,
                name: pack.name,
                packVersion: pack.packVersion,
                schemaVersion: pack.schemaVersion,
                summary: pack.summary,
                projectCount: pack.projects.count,
                filterCount: pack.filters.count,
                projectHierarchy: pack.projectHierarchyPaths()
            )
        }

        if asJSON {
            return try encodePrettyJSON(summaries)
        }

        var lines: [String] = []
        for pack in summaries {
            lines.append("\(pack.id) (v\(pack.packVersion)) — \(pack.name)")
            lines.append("  \(pack.summary)")
            lines.append("  Projects: \(pack.projectCount), Filters: \(pack.filterCount)")
        }
        return lines.joined(separator: "\n")
    }

    private static func runTemplatesInit(args: [String]) throws -> String {
        guard let packID = args.first, !packID.hasPrefix("-") else {
            throw CLIError.usage("Missing <pack-id>. Usage: timefloo templates init <pack-id> --db <sqlite-path> [--dry-run] [--json]")
        }
        guard let pack = StarterTemplateCatalog.pack(withID: packID) else {
            let valid = StarterTemplateCatalog.allPacks.map(\.id).joined(separator: ", ")
            throw CLIError.runtime("Unknown starter template pack '\(packID)'. Available packs: \(valid)")
        }

        var dbPath: String?
        var dryRun = false
        var asJSON = false
        var i = 1
        while i < args.count {
            let arg = args[i]
            switch arg {
            case "--db":
                guard i + 1 < args.count else { throw CLIError.usage("Missing value for --db") }
                dbPath = args[i + 1]
                i += 2
            case "--dry-run":
                dryRun = true
                i += 1
            case "--json":
                asJSON = true
                i += 1
            default:
                throw CLIError.usage("Unknown argument '\(arg)' for templates init.")
            }
        }

        guard let dbPath, !dbPath.isEmpty else {
            throw CLIError.usage("Missing required --db <sqlite-path> option.")
        }

        let store = try SQLiteStore(path: dbPath)
        let report = try store.applyStarterPack(pack, dryRun: dryRun)

        if asJSON {
            return try encodePrettyJSON(report)
        }

        let mode = dryRun ? "DRY-RUN" : "COMMITTED"
        var lines = [
            "[\(mode)] Starter pack '\(report.packName)' (\(report.packID) v\(report.packVersion))",
            "  Projects to add: \(report.addedProjectCount) (skipped existing: \(report.skippedProjectCount))",
            "  Filters to add:  \(report.addedFilterCount) (skipped existing: \(report.skippedFilterCount))",
            "  Rule audit:      \(report.auditReport.errorCount) errors across \(report.auditReport.auditedProjectCount) rule(s)",
        ]
        for path in report.projectHierarchyAdditions {
            lines.append("    + \(path)")
        }
        for issue in report.auditReport.issues {
            lines.append("    ! [\(issue.kind.rawValue)] \(issue.message)")
        }
        return lines.joined(separator: "\n")
    }

    private static func runImportTiming(args: [String]) throws -> String {
        guard let filePath = args.first, !filePath.hasPrefix("-") else {
            throw CLIError.usage("Missing <file-path>. Usage: timefloo import timing <file-path> --db <sqlite-path> [--format auto|json|csv] [--device-id <id>] [--dry-run] [--include-titles] [--include-paths] [--json]")
        }

        var dbPath: String?
        var formatRaw = "auto"
        var deviceID = "local-macos"
        var dryRun = false
        var includeTitles = false
        var includePaths = false
        var asJSON = false

        var i = 1
        while i < args.count {
            let arg = args[i]
            switch arg {
            case "--db":
                guard i + 1 < args.count else { throw CLIError.usage("Missing value for --db") }
                dbPath = args[i + 1]
                i += 2
            case "--format":
                guard i + 1 < args.count else { throw CLIError.usage("Missing value for --format") }
                formatRaw = args[i + 1].lowercased()
                i += 2
            case "--device-id":
                guard i + 1 < args.count else { throw CLIError.usage("Missing value for --device-id") }
                deviceID = args[i + 1]
                i += 2
            case "--dry-run":
                dryRun = true
                i += 1
            case "--include-titles":
                includeTitles = true
                i += 1
            case "--include-paths":
                includePaths = true
                i += 1
            case "--json":
                asJSON = true
                i += 1
            default:
                throw CLIError.usage("Unknown argument '\(arg)' for import timing.")
            }
        }

        guard let dbPath, !dbPath.isEmpty else {
            throw CLIError.usage("Missing required --db <sqlite-path> option.")
        }

        let fileURL = URL(fileURLWithPath: filePath)
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            throw CLIError.runtime("Failed to read file '\(filePath)': \(error.localizedDescription)")
        }

        let format: TimingExportFormat
        switch formatRaw {
        case "auto":
            format = try TimingExportImporter.detectFormat(filePath: filePath, data: data)
        case "json":
            format = .json
        case "csv":
            format = .csv
        default:
            throw CLIError.usage("Unsupported --format '\(formatRaw)'. Expected auto, json, or csv.")
        }

        let store = try SQLiteStore(path: dbPath)
        let privacy = ImportPrivacyOptions(includeTitles: includeTitles, includePaths: includePaths)
        let report = try TimingExportImporter.runImport(
            data: data,
            format: format,
            store: store,
            deviceID: deviceID,
            privacyOptions: privacy,
            dryRun: dryRun
        )

        if asJSON {
            return try encodePrettyJSON(report)
        }

        let mode: String
        if report.alreadyImported {
            mode = dryRun ? "DRY-RUN (ALREADY IMPORTED)" : "SKIPPED (ALREADY IMPORTED)"
        } else {
            mode = dryRun ? "DRY-RUN" : "COMMITTED"
        }
        var lines = [
            "[\(mode)] Timing \(report.format.rawValue.uppercased()) import (SHA-256: \(report.fileHash))",
            "  Projects:       \(report.projectCount) (new: \(report.newProjectCount))",
            "  Applications:   \(report.applicationCount)",
            "  AppActivities:  \(report.appActivityCount)",
            "  TaskActivities: \(report.taskActivityCount)",
            "  Sanitized:      \(report.sanitization.strippedURLCount) URLs, \(report.sanitization.strippedTitleCount) titles, \(report.sanitization.strippedPathCount) paths",
        ]
        for path in report.projectHierarchyAdditions {
            lines.append("    + \(path)")
        }
        return lines.joined(separator: "\n")
    }
}
