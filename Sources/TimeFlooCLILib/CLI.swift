import Foundation
import TimeFlooCore

public struct CLIResult: Equatable, Sendable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String

    public init(exitCode: Int32, stdout: String = "", stderr: String = "") {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }
}

public enum TimeFlooCLIRunner {
    public static let usageText = """
    Usage:
      timefloo export --db <path> [--format <csv|json|markdown>] [--billing-status <status>] [--project <id>] [--client <name>] [--from <iso8601>] [--to <iso8601>] [--output <path>]
      timefloo billing update --db <path> --set-status <status> [--billing-status <status>] [--project <id>] [--client <name>] [--from <iso8601>] [--to <iso8601>] [--dry-run | --apply] [--format <text|json>]

    Billing statuses:
      undetermined, non_billable, billable, billed, paid
    """

    public static func run(arguments: [String]) -> CLIResult {
        guard let command = arguments.first else {
            return CLIResult(exitCode: 0, stdout: usageText + "\n")
        }

        switch command {
        case "--help", "-h", "help":
            return CLIResult(exitCode: 0, stdout: usageText + "\n")
        case "export":
            return runExport(Array(arguments.dropFirst()))
        case "billing":
            guard let subcommand = arguments.dropFirst().first else {
                return CLIResult(exitCode: 1, stderr: "Missing subcommand for 'billing'. Expected 'update'.\n\(usageText)\n")
            }
            if subcommand == "update" {
                return runBillingUpdate(Array(arguments.dropFirst(2)))
            }
            return CLIResult(exitCode: 1, stderr: "Unknown billing subcommand '\(subcommand)'. Expected 'update'.\n")
        default:
            return CLIResult(exitCode: 1, stderr: "Unknown command '\(command)'.\n\(usageText)\n")
        }
    }

    private static func runExport(_ args: [String]) -> CLIResult {
        var dbPath: String?
        var format: ExportFormat = .json
        var filter = BillingFilter()
        var outputPath: String?

        var i = 0
        while i < args.count {
            let arg = args[i]
            switch arg {
            case "--db":
                guard let val = nextValue(args, &i) else {
                    return CLIResult(exitCode: 1, stderr: "Missing value for --db.\n")
                }
                dbPath = val
            case "--format":
                guard let val = nextValue(args, &i) else {
                    return CLIResult(exitCode: 1, stderr: "Missing value for --format.\n")
                }
                guard let parsed = ExportFormat(rawValue: val.lowercased()) else {
                    return CLIResult(exitCode: 1, stderr: "Invalid format '\(val)'. Expected csv, json, or markdown.\n")
                }
                format = parsed
            case "--billing-status":
                guard let val = nextValue(args, &i) else {
                    return CLIResult(exitCode: 1, stderr: "Missing value for --billing-status.\n")
                }
                guard let parsed = BillingStatus(rawValue: val) else {
                    return CLIResult(exitCode: 1, stderr: "Invalid billing status '\(val)'.\n")
                }
                filter.billingStatus = parsed
            case "--project":
                guard let val = nextValue(args, &i) else {
                    return CLIResult(exitCode: 1, stderr: "Missing value for --project.\n")
                }
                filter.projectID = val
            case "--client":
                guard let val = nextValue(args, &i) else {
                    return CLIResult(exitCode: 1, stderr: "Missing value for --client.\n")
                }
                filter.clientName = val
            case "--from":
                guard let val = nextValue(args, &i) else {
                    return CLIResult(exitCode: 1, stderr: "Missing value for --from.\n")
                }
                filter.startAfter = val
            case "--to":
                guard let val = nextValue(args, &i) else {
                    return CLIResult(exitCode: 1, stderr: "Missing value for --to.\n")
                }
                filter.endBefore = val
            case "--output", "-o":
                guard let val = nextValue(args, &i) else {
                    return CLIResult(exitCode: 1, stderr: "Missing value for --output.\n")
                }
                outputPath = val
            default:
                return CLIResult(exitCode: 1, stderr: "Unknown option '\(arg)'.\n")
            }
            i += 1
        }

        guard let dbPath else {
            return CLIResult(exitCode: 1, stderr: "Missing required option --db <path>.\n")
        }

        do {
            let store = try SQLiteStore(path: dbPath)
            let report = try store.queryBillingReport(filter: filter)
            let rendered = try BillingExporter.export(report, format: format)

            if let outputPath {
                try rendered.write(toFile: outputPath, atomically: true, encoding: .utf8)
                return CLIResult(exitCode: 0, stdout: "Exported \(report.entries.count) entries to \(outputPath)\n")
            }
            return CLIResult(exitCode: 0, stdout: rendered)
        } catch {
            return CLIResult(exitCode: 1, stderr: "Error: \(error)\n")
        }
    }

    private static func runBillingUpdate(_ args: [String]) -> CLIResult {
        var dbPath: String?
        var targetStatus: BillingStatus?
        var filter = BillingFilter()
        var apply = false
        var outputJSON = false

        var i = 0
        while i < args.count {
            let arg = args[i]
            switch arg {
            case "--db":
                guard let val = nextValue(args, &i) else {
                    return CLIResult(exitCode: 1, stderr: "Missing value for --db.\n")
                }
                dbPath = val
            case "--set-status":
                guard let val = nextValue(args, &i) else {
                    return CLIResult(exitCode: 1, stderr: "Missing value for --set-status.\n")
                }
                guard let parsed = BillingStatus(rawValue: val) else {
                    return CLIResult(exitCode: 1, stderr: "Invalid target billing status '\(val)'.\n")
                }
                targetStatus = parsed
            case "--billing-status":
                guard let val = nextValue(args, &i) else {
                    return CLIResult(exitCode: 1, stderr: "Missing value for --billing-status.\n")
                }
                guard let parsed = BillingStatus(rawValue: val) else {
                    return CLIResult(exitCode: 1, stderr: "Invalid billing status filter '\(val)'.\n")
                }
                filter.billingStatus = parsed
            case "--project":
                guard let val = nextValue(args, &i) else {
                    return CLIResult(exitCode: 1, stderr: "Missing value for --project.\n")
                }
                filter.projectID = val
            case "--client":
                guard let val = nextValue(args, &i) else {
                    return CLIResult(exitCode: 1, stderr: "Missing value for --client.\n")
                }
                filter.clientName = val
            case "--from":
                guard let val = nextValue(args, &i) else {
                    return CLIResult(exitCode: 1, stderr: "Missing value for --from.\n")
                }
                filter.startAfter = val
            case "--to":
                guard let val = nextValue(args, &i) else {
                    return CLIResult(exitCode: 1, stderr: "Missing value for --to.\n")
                }
                filter.endBefore = val
            case "--apply":
                apply = true
            case "--dry-run":
                apply = false
            case "--format":
                guard let val = nextValue(args, &i) else {
                    return CLIResult(exitCode: 1, stderr: "Missing value for --format.\n")
                }
                switch val.lowercased() {
                case "json":
                    outputJSON = true
                case "text":
                    outputJSON = false
                default:
                    return CLIResult(exitCode: 1, stderr: "Invalid format '\(val)'. Expected text or json.\n")
                }
            default:
                return CLIResult(exitCode: 1, stderr: "Unknown option '\(arg)'.\n")
            }
            i += 1
        }

        guard let dbPath else {
            return CLIResult(exitCode: 1, stderr: "Missing required option --db <path>.\n")
        }
        guard let targetStatus else {
            return CLIResult(exitCode: 1, stderr: "Missing required option --set-status <status>.\n")
        }

        do {
            let store = try SQLiteStore(path: dbPath)
            let result: BillingUpdatePreview
            if apply {
                result = try store.applyBulkBillingStatusUpdate(filter: filter, targetStatus: targetStatus)
            } else {
                result = try store.previewBulkBillingStatusUpdate(filter: filter, targetStatus: targetStatus)
            }

            if outputJSON {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                let data = try encoder.encode(result)
                return CLIResult(exitCode: 0, stdout: String(decoding: data, as: UTF8.self) + "\n")
            }

            var lines: [String] = []
            if result.dryRun {
                lines.append("[DRY-RUN] Matched \(result.matchedCount) activities (no changes written; pass --apply to mutate).")
            } else {
                lines.append("[APPLIED] Updated \(result.updatedCount) of \(result.matchedCount) matched activities to '\(result.targetStatus.rawValue)'.")
            }
            for item in result.items {
                let current = item.currentEffectiveStatus?.rawValue ?? "undetermined"
                lines.append("  - [\(item.kind.rawValue)] \(item.id) (\(item.label)): \(current) -> \(item.targetStatus.rawValue) (\(item.durationSeconds)s)")
            }
            return CLIResult(exitCode: 0, stdout: lines.joined(separator: "\n") + "\n")
        } catch {
            return CLIResult(exitCode: 1, stderr: "Error: \(error)\n")
        }
    }

    private static func nextValue(_ args: [String], _ index: inout Int) -> String? {
        guard index + 1 < args.count else { return nil }
        index += 1
        return args[index]
    }
}
