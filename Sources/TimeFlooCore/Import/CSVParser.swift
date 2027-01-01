import Foundation

/// Pure-Swift RFC 4180 CSV parser supporting quoted fields, escaped quotes,
/// embedded commas/newlines, and CRLF or LF line endings.
public enum CSVParser {
    public static func parseRows(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var currentRow: [String] = []
        var currentField = ""
        var inQuotes = false

        // Strip UTF-8 BOM if present.
        let cleaned = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        let chars = Array(cleaned)
        var i = 0

        while i < chars.count {
            let c = chars[i]
            if inQuotes {
                if c == "\"" {
                    if i + 1 < chars.count && chars[i + 1] == "\"" {
                        currentField.append("\"")
                        i += 2
                        continue
                    } else {
                        inQuotes = false
                    }
                } else {
                    currentField.append(c)
                }
            } else {
                if c == "\"" {
                    inQuotes = true
                } else if c == "," {
                    currentRow.append(currentField)
                    currentField = ""
                } else if c == "\r" {
                    if i + 1 < chars.count && chars[i + 1] == "\n" {
                        i += 1
                    }
                    currentRow.append(currentField)
                    currentField = ""
                    if !currentRow.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) {
                        rows.append(currentRow)
                    }
                    currentRow = []
                } else if c == "\n" {
                    currentRow.append(currentField)
                    currentField = ""
                    if !currentRow.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) {
                        rows.append(currentRow)
                    }
                    currentRow = []
                } else {
                    currentField.append(c)
                }
            }
            i += 1
        }

        if !currentField.isEmpty || !currentRow.isEmpty {
            currentRow.append(currentField)
            if !currentRow.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) {
                rows.append(currentRow)
            }
        }

        return rows
    }

    public static func parseDictionaries(_ text: String) -> [[String: String]] {
        let rows = parseRows(text)
        guard let headerRow = rows.first, !headerRow.isEmpty else {
            return []
        }
        let headers = headerRow.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        var result: [[String: String]] = []
        for row in rows.dropFirst() {
            var dict: [String: String] = [:]
            for (index, header) in headers.enumerated() where !header.isEmpty {
                let value = index < row.count ? row[index] : ""
                dict[header] = value
            }
            result.append(dict)
        }
        return result
    }
}
