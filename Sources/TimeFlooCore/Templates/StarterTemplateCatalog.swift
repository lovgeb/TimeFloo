import Foundation

public struct StarterTemplatePack: Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let packVersion: String
    public let schemaVersion: String
    public let summary: String
    public let projects: [Project]
    public let filters: [Filter]

    public init(
        id: String,
        name: String,
        packVersion: String = "1.0",
        schemaVersion: String = "1.0",
        summary: String,
        projects: [Project],
        filters: [Filter]
    ) {
        self.id = id
        self.name = name
        self.packVersion = packVersion
        self.schemaVersion = schemaVersion
        self.summary = summary
        self.projects = projects
        self.filters = filters
    }

    public func projectHierarchyPaths() -> [String] {
        let byID = Dictionary(uniqueKeysWithValues: projects.map { ($0.id, $0) })
        return projects.map { project in
            var parts: [String] = [project.title]
            var currentParentID = project.parentID
            var guardCount = 0
            while let pid = currentParentID, let parent = byID[pid], guardCount < 16 {
                parts.insert(parent.title, at: 0)
                currentParentID = parent.parentID
                guardCount += 1
            }
            return parts.joined(separator: " > ")
        }
    }
}

public struct StarterPackApplyReport: Codable, Equatable, Sendable {
    public let packID: String
    public let packName: String
    public let packVersion: String
    public let dryRun: Bool
    public let addedProjectCount: Int
    public let skippedProjectCount: Int
    public let addedFilterCount: Int
    public let skippedFilterCount: Int
    public let projectHierarchyAdditions: [String]
    public let auditReport: RuleAuditReport

    public init(
        packID: String,
        packName: String,
        packVersion: String,
        dryRun: Bool,
        addedProjectCount: Int,
        skippedProjectCount: Int,
        addedFilterCount: Int,
        skippedFilterCount: Int,
        projectHierarchyAdditions: [String],
        auditReport: RuleAuditReport
    ) {
        self.packID = packID
        self.packName = packName
        self.packVersion = packVersion
        self.dryRun = dryRun
        self.addedProjectCount = addedProjectCount
        self.skippedProjectCount = skippedProjectCount
        self.addedFilterCount = addedFilterCount
        self.skippedFilterCount = skippedFilterCount
        self.projectHierarchyAdditions = projectHierarchyAdditions
        self.auditReport = auditReport
    }
}

public enum StarterTemplateCatalog {
    public static let allPacks: [StarterTemplatePack] = [
        softwareEngineeringPack,
        clientConsultingPack,
        productDesignPack,
    ]

    public static func pack(withID id: String) -> StarterTemplatePack? {
        let normalized = id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return allPacks.first { $0.id == normalized }
    }

    private static func encodeRule(_ spec: RuleSpec) -> String {
        (try? spec.toJSONString()) ?? "{\"conditions\":[],\"match\":\"any\"}"
    }

    public static let softwareEngineeringPack = StarterTemplatePack(
        id: "software-engineering",
        name: "Software Engineering",
        packVersion: "1.0",
        schemaVersion: "1.0",
        summary: "Hierarchical projects, JSON rules, and saved filters for coding, code review, terminal/DevOps, documentation, and team communication.",
        projects: [
            Project(
                id: "tpl-se-engineering",
                parentID: nil,
                title: "Engineering",
                color: "#2563EB",
                sortOrder: 0,
                productivityScore: 2,
                ruleSpecJSON: nil,
                rulePriority: 100
            ),
            Project(
                id: "tpl-se-coding",
                parentID: "tpl-se-engineering",
                title: "Coding & IDEs",
                color: "#1D4ED8",
                sortOrder: 1,
                productivityScore: 2,
                ruleSpecJSON: encodeRule(
                    RuleSpec(
                        match: .any,
                        conditions: [
                            RuleCondition(field: .identifier, op: .equals, value: "com.apple.dt.xcode"),
                            RuleCondition(field: .identifier, op: .equals, value: "com.microsoft.vscode"),
                            RuleCondition(field: .identifier, op: .prefix, value: "com.jetbrains."),
                            RuleCondition(field: .identifier, op: .equals, value: "dev.zed.zed"),
                        ]
                    )
                ),
                rulePriority: 10
            ),
            Project(
                id: "tpl-se-code-review",
                parentID: "tpl-se-engineering",
                title: "Code Review & Git",
                color: "#0284C7",
                sortOrder: 2,
                productivityScore: 2,
                ruleSpecJSON: encodeRule(
                    RuleSpec(
                        match: .any,
                        conditions: [
                            RuleCondition(field: .hostname, op: .suffix, value: "github.com"),
                            RuleCondition(field: .hostname, op: .suffix, value: "gitlab.com"),
                            RuleCondition(field: .identifier, op: .equals, value: "com.github.githubclient"),
                        ]
                    )
                ),
                rulePriority: 20
            ),
            Project(
                id: "tpl-se-terminal",
                parentID: "tpl-se-engineering",
                title: "Terminal & DevOps",
                color: "#0F766E",
                sortOrder: 3,
                productivityScore: 2,
                ruleSpecJSON: encodeRule(
                    RuleSpec(
                        match: .any,
                        conditions: [
                            RuleCondition(field: .identifier, op: .equals, value: "com.apple.terminal"),
                            RuleCondition(field: .identifier, op: .equals, value: "com.googlecode.iterm2"),
                            RuleCondition(field: .identifier, op: .equals, value: "com.mitchellh.ghostty"),
                            RuleCondition(field: .identifier, op: .equals, value: "com.docker.docker"),
                        ]
                    )
                ),
                rulePriority: 30
            ),
            Project(
                id: "tpl-se-docs",
                parentID: "tpl-se-engineering",
                title: "Technical Docs & Research",
                color: "#4F46E5",
                sortOrder: 4,
                productivityScore: 1,
                ruleSpecJSON: encodeRule(
                    RuleSpec(
                        match: .any,
                        conditions: [
                            RuleCondition(field: .hostname, op: .suffix, value: "developer.apple.com"),
                            RuleCondition(field: .hostname, op: .suffix, value: "swift.org"),
                            RuleCondition(field: .hostname, op: .suffix, value: "stackoverflow.com"),
                        ]
                    )
                ),
                rulePriority: 40
            ),
            Project(
                id: "tpl-se-communication",
                parentID: nil,
                title: "Communication",
                color: "#D97706",
                sortOrder: 5,
                productivityScore: 0,
                ruleSpecJSON: nil,
                rulePriority: 100
            ),
            Project(
                id: "tpl-se-chat",
                parentID: "tpl-se-communication",
                title: "Team Chat",
                color: "#F59E0B",
                sortOrder: 6,
                productivityScore: 0,
                ruleSpecJSON: encodeRule(
                    RuleSpec(
                        match: .any,
                        conditions: [
                            RuleCondition(field: .identifier, op: .equals, value: "com.tinyspeck.slackmacgap"),
                            RuleCondition(field: .identifier, op: .equals, value: "com.hnc.discord"),
                        ]
                    )
                ),
                rulePriority: 50
            ),
            Project(
                id: "tpl-se-meetings",
                parentID: "tpl-se-communication",
                title: "Meetings",
                color: "#EA580C",
                sortOrder: 7,
                productivityScore: 0,
                ruleSpecJSON: encodeRule(
                    RuleSpec(
                        match: .any,
                        conditions: [
                            RuleCondition(field: .identifier, op: .equals, value: "us.zoom.xos"),
                            RuleCondition(field: .hostname, op: .suffix, value: "meet.google.com"),
                        ]
                    )
                ),
                rulePriority: 60
            ),
        ],
        filters: [
            Filter(
                id: "tpl-se-filter-deep-work",
                parentID: nil,
                title: "Deep Engineering Work",
                filterSpecJSON: "{\"minProductivityScore\":2,\"projectIDs\":[\"tpl-se-coding\",\"tpl-se-code-review\",\"tpl-se-terminal\"]}",
                sortOrder: 0
            ),
            Filter(
                id: "tpl-se-filter-comms",
                parentID: nil,
                title: "Meetings & Team Chat",
                filterSpecJSON: "{\"projectIDs\":[\"tpl-se-chat\",\"tpl-se-meetings\"]}",
                sortOrder: 1
            ),
        ]
    )

    public static let clientConsultingPack = StarterTemplatePack(
        id: "client-consulting",
        name: "Client Consulting",
        packVersion: "1.0",
        schemaVersion: "1.0",
        summary: "Billable client delivery, strategy documents, client calls, and business operations templates.",
        projects: [
            Project(
                id: "tpl-cc-delivery",
                parentID: nil,
                title: "Client Delivery",
                color: "#059669",
                sortOrder: 0,
                productivityScore: 2,
                ruleSpecJSON: nil,
                rulePriority: 100
            ),
            Project(
                id: "tpl-cc-strategy",
                parentID: "tpl-cc-delivery",
                title: "Strategy & Deliverables",
                color: "#10B981",
                sortOrder: 1,
                productivityScore: 2,
                ruleSpecJSON: encodeRule(
                    RuleSpec(
                        match: .any,
                        conditions: [
                            RuleCondition(field: .identifier, op: .equals, value: "com.apple.iwork.keynote"),
                            RuleCondition(field: .identifier, op: .equals, value: "com.apple.iwork.numbers"),
                            RuleCondition(field: .hostname, op: .suffix, value: "docs.google.com"),
                            RuleCondition(field: .hostname, op: .suffix, value: "notion.so"),
                        ]
                    )
                ),
                rulePriority: 10
            ),
            Project(
                id: "tpl-cc-calls",
                parentID: "tpl-cc-delivery",
                title: "Client Calls & Workshops",
                color: "#0D9488",
                sortOrder: 2,
                productivityScore: 2,
                ruleSpecJSON: encodeRule(
                    RuleSpec(
                        match: .any,
                        conditions: [
                            RuleCondition(field: .identifier, op: .equals, value: "us.zoom.xos"),
                            RuleCondition(field: .hostname, op: .suffix, value: "meet.google.com"),
                            RuleCondition(field: .hostname, op: .suffix, value: "teams.microsoft.com"),
                        ]
                    )
                ),
                rulePriority: 20
            ),
            Project(
                id: "tpl-cc-ops",
                parentID: nil,
                title: "Business Operations",
                color: "#6366F1",
                sortOrder: 3,
                productivityScore: 1,
                ruleSpecJSON: nil,
                rulePriority: 100
            ),
            Project(
                id: "tpl-cc-email",
                parentID: "tpl-cc-ops",
                title: "Email & Scheduling",
                color: "#8B5CF6",
                sortOrder: 4,
                productivityScore: 1,
                ruleSpecJSON: encodeRule(
                    RuleSpec(
                        match: .any,
                        conditions: [
                            RuleCondition(field: .identifier, op: .equals, value: "com.apple.mail"),
                            RuleCondition(field: .identifier, op: .equals, value: "com.apple.ical"),
                            RuleCondition(field: .hostname, op: .suffix, value: "calendar.google.com"),
                        ]
                    )
                ),
                rulePriority: 30
            ),
            Project(
                id: "tpl-cc-invoicing",
                parentID: "tpl-cc-ops",
                title: "Proposals & Invoicing",
                color: "#7C3AED",
                sortOrder: 5,
                productivityScore: 1,
                ruleSpecJSON: encodeRule(
                    RuleSpec(
                        match: .any,
                        conditions: [
                            RuleCondition(field: .hostname, op: .suffix, value: "stripe.com"),
                            RuleCondition(field: .hostname, op: .suffix, value: "quickbooks.intuit.com"),
                        ]
                    )
                ),
                rulePriority: 40
            ),
        ],
        filters: [
            Filter(
                id: "tpl-cc-filter-billable",
                parentID: nil,
                title: "Billable Client Delivery",
                filterSpecJSON: "{\"projectIDs\":[\"tpl-cc-strategy\",\"tpl-cc-calls\"]}",
                sortOrder: 0
            ),
            Filter(
                id: "tpl-cc-filter-ops",
                parentID: nil,
                title: "Admin & Operations",
                filterSpecJSON: "{\"projectIDs\":[\"tpl-cc-email\",\"tpl-cc-invoicing\"]}",
                sortOrder: 1
            ),
        ]
    )

    public static let productDesignPack = StarterTemplatePack(
        id: "product-design",
        name: "Product & Design",
        packVersion: "1.0",
        schemaVersion: "1.0",
        summary: "UI design, prototyping, specs, roadmaps, and user research project templates.",
        projects: [
            Project(
                id: "tpl-pd-design",
                parentID: nil,
                title: "Design",
                color: "#EC4899",
                sortOrder: 0,
                productivityScore: 2,
                ruleSpecJSON: nil,
                rulePriority: 100
            ),
            Project(
                id: "tpl-pd-ui",
                parentID: "tpl-pd-design",
                title: "UI & Prototyping",
                color: "#DB2777",
                sortOrder: 1,
                productivityScore: 2,
                ruleSpecJSON: encodeRule(
                    RuleSpec(
                        match: .any,
                        conditions: [
                            RuleCondition(field: .identifier, op: .equals, value: "com.figma.desktop"),
                            RuleCondition(field: .hostname, op: .suffix, value: "figma.com"),
                            RuleCondition(field: .identifier, op: .equals, value: "com.bohemiancoding.sketch3"),
                        ]
                    )
                ),
                rulePriority: 10
            ),
            Project(
                id: "tpl-pd-product",
                parentID: nil,
                title: "Product Planning",
                color: "#0EA5E9",
                sortOrder: 2,
                productivityScore: 2,
                ruleSpecJSON: nil,
                rulePriority: 100
            ),
            Project(
                id: "tpl-pd-specs",
                parentID: "tpl-pd-product",
                title: "Specs & Roadmaps",
                color: "#0284C7",
                sortOrder: 3,
                productivityScore: 2,
                ruleSpecJSON: encodeRule(
                    RuleSpec(
                        match: .any,
                        conditions: [
                            RuleCondition(field: .hostname, op: .suffix, value: "linear.app"),
                            RuleCondition(field: .hostname, op: .suffix, value: "notion.so"),
                            RuleCondition(field: .hostname, op: .suffix, value: "miro.com"),
                        ]
                    )
                ),
                rulePriority: 20
            ),
        ],
        filters: [
            Filter(
                id: "tpl-pd-filter-maker",
                parentID: nil,
                title: "Design & Spec Maker Time",
                filterSpecJSON: "{\"projectIDs\":[\"tpl-pd-ui\",\"tpl-pd-specs\"]}",
                sortOrder: 0
            ),
        ]
    )
}
