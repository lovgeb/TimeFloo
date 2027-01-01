import Foundation

public enum ExportFormat: String, Codable, Equatable, Sendable, CaseIterable {
    case csv
    case json
    case markdown
}

public enum ActivityKind: String, Codable, Equatable, Sendable {
    case appActivity = "app_activity"
    case taskActivity = "task_activity"
}

public struct BillingFilter: Equatable, Sendable {
    public var billingStatus: BillingStatus?
    public var projectID: String?
    public var clientName: String?
    public var startAfter: String?
    public var endBefore: String?

    public init(
        billingStatus: BillingStatus? = nil,
        projectID: String? = nil,
        clientName: String? = nil,
        startAfter: String? = nil,
        endBefore: String? = nil
    ) {
        self.billingStatus = billingStatus
        self.projectID = projectID
        self.clientName = clientName
        self.startAfter = startAfter
        self.endBefore = endBefore
    }
}

public struct BillingExportEntry: Codable, Equatable, Sendable {
    public var kind: ActivityKind
    public var id: String
    public var label: String
    public var projectID: String?
    public var projectTitle: String?
    public var clientName: String?
    public var startAt: String
    public var endAt: String
    public var durationSeconds: Int
    public var billingStatus: BillingStatus?
    public var billableDurationSeconds: Int
    public var hourlyRateMinor: Int?
    public var billableAmountMinor: Int?
    public var currencyCode: String?

    public init(
        kind: ActivityKind,
        id: String,
        label: String,
        projectID: String?,
        projectTitle: String?,
        clientName: String?,
        startAt: String,
        endAt: String,
        durationSeconds: Int,
        billingStatus: BillingStatus?,
        billableDurationSeconds: Int,
        hourlyRateMinor: Int?,
        billableAmountMinor: Int?,
        currencyCode: String?
    ) {
        self.kind = kind
        self.id = id
        self.label = label
        self.projectID = projectID
        self.projectTitle = projectTitle
        self.clientName = clientName
        self.startAt = startAt
        self.endAt = endAt
        self.durationSeconds = durationSeconds
        self.billingStatus = billingStatus
        self.billableDurationSeconds = billableDurationSeconds
        self.hourlyRateMinor = hourlyRateMinor
        self.billableAmountMinor = billableAmountMinor
        self.currencyCode = currencyCode
    }
}

public struct CurrencyRollup: Codable, Equatable, Sendable {
    public var currencyCode: String
    public var entryCount: Int
    public var billableDurationSeconds: Int
    public var billableAmountMinor: Int

    public init(
        currencyCode: String,
        entryCount: Int,
        billableDurationSeconds: Int,
        billableAmountMinor: Int
    ) {
        self.currencyCode = currencyCode
        self.entryCount = entryCount
        self.billableDurationSeconds = billableDurationSeconds
        self.billableAmountMinor = billableAmountMinor
    }
}

public struct BillingReport: Codable, Equatable, Sendable {
    public var entries: [BillingExportEntry]
    public var totalDurationSeconds: Int
    public var totalBillableDurationSeconds: Int
    /// Per-currency rollups sorted by ISO 4217 currencyCode.
    /// Monetary amounts are never summed across different currencies.
    public var currencyTotals: [CurrencyRollup]

    public init(
        entries: [BillingExportEntry],
        totalDurationSeconds: Int,
        totalBillableDurationSeconds: Int,
        currencyTotals: [CurrencyRollup]
    ) {
        self.entries = entries
        self.totalDurationSeconds = totalDurationSeconds
        self.totalBillableDurationSeconds = totalBillableDurationSeconds
        self.currencyTotals = currencyTotals
    }
}

public struct BillingUpdateItem: Codable, Equatable, Sendable {
    public var kind: ActivityKind
    public var id: String
    public var label: String
    public var projectID: String?
    public var currentExplicitStatus: BillingStatus?
    public var currentEffectiveStatus: BillingStatus?
    public var targetStatus: BillingStatus
    public var durationSeconds: Int

    public init(
        kind: ActivityKind,
        id: String,
        label: String,
        projectID: String?,
        currentExplicitStatus: BillingStatus?,
        currentEffectiveStatus: BillingStatus?,
        targetStatus: BillingStatus,
        durationSeconds: Int
    ) {
        self.kind = kind
        self.id = id
        self.label = label
        self.projectID = projectID
        self.currentExplicitStatus = currentExplicitStatus
        self.currentEffectiveStatus = currentEffectiveStatus
        self.targetStatus = targetStatus
        self.durationSeconds = durationSeconds
    }
}

public struct BillingUpdatePreview: Codable, Equatable, Sendable {
    public var dryRun: Bool
    public var targetStatus: BillingStatus
    public var matchedCount: Int
    public var updatedCount: Int
    public var items: [BillingUpdateItem]

    public init(
        dryRun: Bool,
        targetStatus: BillingStatus,
        matchedCount: Int,
        updatedCount: Int,
        items: [BillingUpdateItem]
    ) {
        self.dryRun = dryRun
        self.targetStatus = targetStatus
        self.matchedCount = matchedCount
        self.updatedCount = updatedCount
        self.items = items
    }
}

public enum BillingResolver {
    /// Resolves the effective billing status for an activity by using the activity's
    /// explicit `billingStatus` when present and falling back to `project?.defaultBillingStatus`.
    public static func effectiveStatus(
        activityStatus: BillingStatus?,
        project: Project?
    ) -> BillingStatus? {
        activityStatus ?? project?.defaultBillingStatus
    }

    /// Computes billable amount in non-negative integer minor currency units using half-up rounding.
    public static func billableAmountMinor(
        durationSeconds: Int,
        hourlyRateMinor: Int
    ) -> Int {
        guard durationSeconds > 0, hourlyRateMinor > 0 else { return 0 }
        let numerator = Int64(durationSeconds) * Int64(hourlyRateMinor) + 1800
        return Int(numerator / 3600)
    }

    /// Parses an ISO-8601 date-time string (with or without fractional seconds).
    public static func parseISO8601(_ value: String) -> Date? {
        let withFractional = ISO8601DateFormatter()
        withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFractional.date(from: value) {
            return date
        }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: value)
    }

    /// Computes non-negative duration in seconds between two ISO-8601 timestamps.
    public static func durationSeconds(startAt: String, endAt: String) -> Int {
        guard let start = parseISO8601(startAt), let end = parseISO8601(endAt) else {
            return 0
        }
        let delta = end.timeIntervalSince(start)
        return max(0, Int(delta.rounded()))
    }

    /// Validates an ISO 4217 three-letter uppercase currency code.
    public static func isValidCurrencyCode(_ code: String) -> Bool {
        guard code.count == 3 else { return false }
        return code.unicodeScalars.allSatisfy { $0.value >= 65 && $0.value <= 90 }
    }

    /// Builds a `BillingReport` with per-currency rollups from raw entries.
    public static func buildReport(entries: [BillingExportEntry]) -> BillingReport {
        var totalDuration = 0
        var totalBillableDuration = 0
        var byCurrency: [String: (count: Int, duration: Int, amount: Int)] = [:]

        for entry in entries {
            totalDuration += entry.durationSeconds
            totalBillableDuration += entry.billableDurationSeconds

            if entry.billableDurationSeconds > 0,
               let currency = entry.currencyCode,
               let amount = entry.billableAmountMinor {
                var acc = byCurrency[currency] ?? (count: 0, duration: 0, amount: 0)
                acc.count += 1
                acc.duration += entry.billableDurationSeconds
                acc.amount += amount
                byCurrency[currency] = acc
            }
        }

        let currencyTotals = byCurrency.keys.sorted().map { code -> CurrencyRollup in
            let acc = byCurrency[code]!
            return CurrencyRollup(
                currencyCode: code,
                entryCount: acc.count,
                billableDurationSeconds: acc.duration,
                billableAmountMinor: acc.amount
            )
        }

        return BillingReport(
            entries: entries,
            totalDurationSeconds: totalDuration,
            totalBillableDurationSeconds: totalBillableDuration,
            currencyTotals: currencyTotals
        )
    }
}

public enum BillingExporter {
    public static func export(_ report: BillingReport, format: ExportFormat) throws -> String {
        switch format {
        case .csv:
            return renderCSV(report)
        case .json:
            return try renderJSON(report)
        case .markdown:
            return renderMarkdown(report)
        }
    }

    public static func formatHours(_ seconds: Int) -> String {
        String(format: "%.2f", Double(seconds) / 3600.0)
    }

    private static func renderJSON(_ report: BillingReport) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(report)
        return String(decoding: data, as: UTF8.self) + "\n"
    }

    private static func renderCSV(_ report: BillingReport) -> String {
        var lines: [String] = []
        lines.append(
            "row_type,kind,id,label,project_id,project_title,client_name,start_at,end_at,duration_seconds,billing_status,billable_duration_seconds,billable_hours,hourly_rate_minor,billable_amount_minor,currency_code"
        )

        for entry in report.entries {
            let fields: [String] = [
                "entry",
                entry.kind.rawValue,
                entry.id,
                entry.label,
                entry.projectID ?? "",
                entry.projectTitle ?? "",
                entry.clientName ?? "",
                entry.startAt,
                entry.endAt,
                String(entry.durationSeconds),
                entry.billingStatus?.rawValue ?? "",
                String(entry.billableDurationSeconds),
                formatHours(entry.billableDurationSeconds),
                entry.hourlyRateMinor.map(String.init) ?? "",
                entry.billableAmountMinor.map(String.init) ?? "",
                entry.currencyCode ?? ""
            ]
            lines.append(fields.map(escapeCSV).joined(separator: ","))
        }

        for rollup in report.currencyTotals {
            let fields: [String] = [
                "currency_total",
                "",
                "",
                "Total (\(rollup.currencyCode))",
                "",
                "",
                "",
                "",
                "",
                "",
                "",
                String(rollup.billableDurationSeconds),
                formatHours(rollup.billableDurationSeconds),
                "",
                String(rollup.billableAmountMinor),
                rollup.currencyCode
            ]
            lines.append(fields.map(escapeCSV).joined(separator: ","))
        }

        return lines.joined(separator: "\n") + "\n"
    }

    private static func renderMarkdown(_ report: BillingReport) -> String {
        var lines: [String] = []
        lines.append("# TimeFloo Billing Export")
        lines.append("")
        lines.append("## Entries")
        lines.append("")
        lines.append("| Kind | ID | Label | Project | Client | Billing Status | Duration (h) | Billable (h) | Rate (minor) | Amount (minor) | Currency |")
        lines.append("| --- | --- | --- | --- | --- | --- | ---: | ---: | ---: | ---: | --- |")

        for entry in report.entries {
            let row = [
                entry.kind.rawValue,
                escapeMarkdown(entry.id),
                escapeMarkdown(entry.label),
                escapeMarkdown(entry.projectTitle ?? entry.projectID ?? "-"),
                escapeMarkdown(entry.clientName ?? "-"),
                entry.billingStatus?.rawValue ?? "undetermined",
                formatHours(entry.durationSeconds),
                formatHours(entry.billableDurationSeconds),
                entry.hourlyRateMinor.map(String.init) ?? "-",
                entry.billableAmountMinor.map(String.init) ?? "-",
                entry.currencyCode ?? "-"
            ]
            lines.append("| " + row.joined(separator: " | ") + " |")
        }

        lines.append("")
        lines.append("## Totals by Currency")
        lines.append("")
        if report.currencyTotals.isEmpty {
            lines.append("_No priced billable entries._")
        } else {
            lines.append("| Currency | Entries | Billable Duration (s) | Billable Hours | Billable Amount (minor) |")
            lines.append("| --- | ---: | ---: | ---: | ---: |")
            for rollup in report.currencyTotals {
                lines.append(
                    "| \(rollup.currencyCode) | \(rollup.entryCount) | \(rollup.billableDurationSeconds) | \(formatHours(rollup.billableDurationSeconds)) | \(rollup.billableAmountMinor) |"
                )
            }
        }
        lines.append("")
        return lines.joined(separator: "\n")
    }

    private static func escapeCSV(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }

    private static func escapeMarkdown(_ value: String) -> String {
        value
            .replacingOccurrences(of: "|", with: "\\|")
            .replacingOccurrences(of: "\n", with: " ")
    }
}
