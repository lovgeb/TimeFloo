import Foundation
import TimeFlooCore

enum BillingCLI {
    static func runExport(_ args: [String]) -> CLIExecutionResult {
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
                    return CLIExecutionResult(exitCode: 1, stdout: "", stderr: "Missing value for --db.\n")
                }
                dbPath = val
            case "--format":
                guard let val = nextValue(args, &i) else {
                    return CLIExecutionResult(exitCode: 1, stdout: "", stderr: "Missing value for --format.\n")
                }
                guard let parsed = ExportFormat(rawValue: val.lowercased()) else {
                    return CLIExecutionResult(exitCode: 1, stdout: "", stderr: "Invalid format '\(val)'. Expected csv, json, or markdown.\n")
                }
                format = parsed
            case "--billing-status":
                guard let val = nextValue(args, &i) else {
                    return CLIExecutionResult(exitCode: 1, stdout: "", stderr: "Missing value for --billing-status.\n")
                }
                guard let parsed = BillingStatus(rawValue: val) else {
                    return CLIExecutionResult(exitCode: 1, stdout: "", stderr: "Invalid billing status '\(val)'.\n")
                }
                filter.billingStatus = parsed
            case "--project":
                guard let val = nextValue(args, &i) else {
                    return CLIExecutionResult(exitCode: 1, stdout: "", stderr: "Missing value for --project.\n")
                }
                filter.projectID = val
            case "--client":
                guard let val = nextValue(args, &i) else {
                    return CLIExecutionResult(exitCode: 1, stdout: "", stderr: "Missing value for --client.\n")
                }
                filter.clientName = val
            case "--from":
                guard let val = nextValue(args, &i) else {
                    return CLIExecutionResult(exitCode: 1, stdout: "", stderr: "Missing value for --from.\n")
                }
                filter.startAfter = val
            case "--to":
                guard let val = nextValue(args, &i) else {
                    return CLIExecutionResult(exitCode: 1, stdout: "", stderr: "Missing value for --to.\n")
                }
                filter.endBefore = val
            case "--output", "-o":
                guard let val = nextValue(args, &i) else {
                    return CLIExecutionResult(exitCode: 1, stdout: "", stderr: "Missing value for --output.\n")
                }
                outputPath = val
            default:
                return CLIExecutionResult(exitCode: 1, stdout: "", stderr: "Unknown option '\(arg)'.\n")
            }
            i += 1
        }

        guard let dbPath else {
            return CLIExecutionResult(exitCode: 1, stdout: "", stderr: "Missing required option --db <path>.\n")
        }

        do {
            let store = try SQLiteStore(path: dbPath)
            let report = try store.queryBillingReport(filter: filter)
            let rendered = try BillingExporter.export(report, format: format)

            if let outputPath {
                try rendered.write(toFile: outputPath, atomically: true, encoding: .utf8)
                return CLIExecutionResult(exitCode: 0, stdout: "Exported \(report.entries.count) entries to \(outputPath)\n")
            }
            return CLIExecutionResult(exitCode: 0, stdout: rendered)
        } catch {
            return CLIExecutionResult(exitCode: 1, stdout: "", stderr: "Error: \(error)\n")
        }
    }

    static func runBillingUpdate(_ args: [String]) -> CLIExecutionResult {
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
                    return CLIExecutionResult(exitCode: 1, stdout: "", stderr: "Missing value for --db.\n")
                }
                dbPath = val
            case "--set-status":
                guard let val = nextValue(args, &i) else {
                    return CLIExecutionResult(exitCode: 1, stdout: "", stderr: "Missing value for --set-status.\n")
                }
                guard let parsed = BillingStatus(rawValue: val) else {
                    return CLIExecutionResult(exitCode: 1, stdout: "", stderr: "Invalid target billing status '\(val)'.\n")
                }
                targetStatus = parsed
            case "--billing-status":
                guard let val = nextValue(args, &i) else {
                    return CLIExecutionResult(exitCode: 1, stdout: "", stderr: "Missing value for --billing-status.\n")
                }
                guard let parsed = BillingStatus(rawValue: val) else {
                    return CLIExecutionResult(exitCode: 1, stdout: "", stderr: "Invalid billing status filter '\(val)'.\n")
                }
                filter.billingStatus = parsed
            case "--project":
                guard let val = nextValue(args, &i) else {
                    return CLIExecutionResult(exitCode: 1, stdout: "", stderr: "Missing value for --project.\n")
                }
                filter.projectID = val
            case "--client":
                guard let val = nextValue(args, &i) else {
                    return CLIExecutionResult(exitCode: 1, stdout: "", stderr: "Missing value for --client.\n")
                }
                filter.clientName = val
            case "--from":
                guard let val = nextValue(args, &i) else {
                    return CLIExecutionResult(exitCode: 1, stdout: "", stderr: "Missing value for --from.\n")
                }
                filter.startAfter = val
            case "--to":
                guard let val = nextValue(args, &i) else {
                    return CLIExecutionResult(exitCode: 1, stdout: "", stderr: "Missing value for --to.\n")
                }
                filter.endBefore = val
            case "--apply":
                apply = true
            case "--dry-run":
                apply = false
            case "--format":
                guard let val = nextValue(args, &i) else {
                    return CLIExecutionResult(exitCode: 1, stdout: "", stderr: "Missing value for --format.\n")
                }
                switch val.lowercased() {
                case "json":
                    outputJSON = true
                case "text":
                    outputJSON = false
                default:
                    return CLIExecutionResult(exitCode: 1, stdout: "", stderr: "Invalid format '\(val)'. Expected text or json.\n")
                }
            default:
                return CLIExecutionResult(exitCode: 1, stdout: "", stderr: "Unknown option '\(arg)'.\n")
            }
            i += 1
        }

        guard let dbPath else {
            return CLIExecutionResult(exitCode: 1, stdout: "", stderr: "Missing required option --db <path>.\n")
        }
        guard let targetStatus else {
            return CLIExecutionResult(exitCode: 1, stdout: "", stderr: "Missing required option --set-status <status>.\n")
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
                return CLIExecutionResult(exitCode: 0, stdout: String(decoding: data, as: UTF8.self) + "\n")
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
            return CLIExecutionResult(exitCode: 0, stdout: lines.joined(separator: "\n") + "\n")
        } catch {
            return CLIExecutionResult(exitCode: 1, stdout: "", stderr: "Error: \(error)\n")
        }
    }

    private static func nextValue(_ args: [String], _ index: inout Int) -> String? {
        guard index + 1 < args.count else { return nil }
        index += 1
        return args[index]
    }
}
