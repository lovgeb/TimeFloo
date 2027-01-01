import Foundation

/// Privacy controls for external report ingestion.
/// By default, TimeFloo keeps window titles and document paths nil and reduces
/// URLs to lowercase hostnames only (no schemes, paths, or query strings).
public struct ImportPrivacyOptions: Equatable, Sendable {
    public let includeTitles: Bool
    public let includePaths: Bool

    public init(includeTitles: Bool = false, includePaths: Bool = false) {
        self.includeTitles = includeTitles
        self.includePaths = includePaths
    }

    public static let `default` = ImportPrivacyOptions()
}

public struct SanitizationStats: Codable, Equatable, Sendable {
    public var strippedURLCount: Int
    public var strippedTitleCount: Int
    public var strippedPathCount: Int

    public init(
        strippedURLCount: Int = 0,
        strippedTitleCount: Int = 0,
        strippedPathCount: Int = 0
    ) {
        self.strippedURLCount = strippedURLCount
        self.strippedTitleCount = strippedTitleCount
        self.strippedPathCount = strippedPathCount
    }
}

public struct SanitizedAppFields: Equatable, Sendable {
    public let domain: String?
    public let title: String?
    public let path: String?

    public init(domain: String?, title: String?, path: String?) {
        self.domain = domain
        self.title = title
        self.path = path
    }
}

public enum ActivitySanitizer {
    /// Extracts a lowercase hostname only from a raw URL or domain string.
    /// Returns `(hostname, wasStripped)` where `wasStripped` is true when a
    /// scheme, userinfo, port, path, query string, or fragment was removed,
    /// or when a non-empty non-hostname URL (e.g. `file:///...`) was cleared.
    public static func sanitizeDomain(_ raw: String?) -> (domain: String?, wasStripped: Bool) {
        guard let raw else { return (nil, false) }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return (nil, false) }

        let loweredOriginal = trimmed.lowercased()
        let hasScheme = trimmed.contains("://")

        // Reject file:// or data: or about: URLs — never leak local paths or payloads as domains.
        if loweredOriginal.hasPrefix("file://")
            || loweredOriginal.hasPrefix("about:")
            || loweredOriginal.hasPrefix("data:")
            || loweredOriginal.hasPrefix("javascript:")
        {
            return (nil, true)
        }

        let candidate = hasScheme ? trimmed : "https://\(trimmed)"
        if let components = URLComponents(string: candidate),
           let host = components.host?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           !host.isEmpty,
           !host.contains(" "),
           !host.contains("/")
        {
            let stripped = hasScheme
                || components.port != nil
                || components.user != nil
                || components.password != nil
                || (!components.path.isEmpty && components.path != "/")
                || components.path == "/"
                || components.query != nil
                || components.fragment != nil
            return (host, stripped)
        }

        // Fallback parsing if URLComponents could not parse unusual query characters.
        var working = trimmed
        var stripped = false
        if let schemeRange = working.range(of: "://") {
            working = String(working[schemeRange.upperBound...])
            stripped = true
        }
        if let atIndex = working.firstIndex(of: "@") {
            working = String(working[working.index(after: atIndex)...])
            stripped = true
        }
        for delimiter in ["/", "?", "#"] {
            if let range = working.range(of: delimiter) {
                working = String(working[..<range.lowerBound])
                stripped = true
            }
        }
        if let colonIndex = working.firstIndex(of: ":") {
            working = String(working[..<colonIndex])
            stripped = true
        }
        let host = working.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !host.isEmpty, !host.contains(" ") else {
            return (nil, true)
        }
        return (host, stripped)
    }

    public static func sanitizeAppActivityFields(
        rawURLOrDomain: String?,
        rawTitle: String?,
        rawPath: String?,
        options: ImportPrivacyOptions = .default,
        stats: inout SanitizationStats
    ) -> SanitizedAppFields {
        let (domain, urlStripped) = sanitizeDomain(rawURLOrDomain)
        if urlStripped {
            stats.strippedURLCount += 1
        }

        let trimmedTitle = rawTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalTitle: String?
        if let trimmedTitle, !trimmedTitle.isEmpty {
            if options.includeTitles {
                finalTitle = trimmedTitle
            } else {
                finalTitle = nil
                stats.strippedTitleCount += 1
            }
        } else {
            finalTitle = nil
        }

        let trimmedPath = rawPath?.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalPath: String?
        if let trimmedPath, !trimmedPath.isEmpty {
            if options.includePaths {
                finalPath = trimmedPath
            } else {
                finalPath = nil
                stats.strippedPathCount += 1
            }
        } else {
            finalPath = nil
        }

        return SanitizedAppFields(domain: domain, title: finalTitle, path: finalPath)
    }
}
