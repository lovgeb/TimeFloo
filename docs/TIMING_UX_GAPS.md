# Timing.app Competitive Gaps & How TimeFloo Surpasses It

> Clean-room product and architecture synthesis based on the read-only findings in [TIMING_REVERSE_ENGINEERING.md](TIMING_REVERSE_ENGINEERING.md). No proprietary text or assets are copied.

---

## 1. Timing Workflows Worth Matching

Before differentiating, TimeFloo should preserve the core workflows that make automated time tracking genuinely useful:

1. **Separated auto vs. manual records with overlap precedence**: Automatic `AppActivity` spans stay distinct from intentional `TaskActivity` time entries so raw history is never overwritten. During aggregation and timeline reporting, `task_precedence_union` is the default reconciliation rule: `TaskActivity` records default to `overlapPolicy: "override_auto"`, subtracting overlapping `AppActivity` seconds from `DailyUsageSummary.totalDurationSeconds` and `DailyEntry.durationSeconds` so concurrent intervals are counted once under the manual `TaskActivity` project instead of double-counting.
2. **Normalized activity dimensions**: Deduplicating `Application`, `Title`, and `Path` keeps SQLite compact and queries fast across months of data.
3. **Hierarchical projects + ordered rules with manual override locking**: Nested projects with deterministic, priority-ordered rule evaluation and retroactive re-application. Retroactive rule runs guarantee that `AppActivity` records with `projectAssignmentSource: "manual"` or `isProjectLocked: true` are preserved and skipped by default unless the user explicitly opts in to a forced override, and dry-run previews report counts of updated records, unchanged records, and skipped manual overrides.
4. **Idle/away-break recovery**: Prompting users to classify away time with coalescing thresholds, call awareness, and never-idle app exclusions.
5. **Dry-run safety for batch changes**: Previewing rule audits and bulk activity reassignments before mutating history.
6. **Local-first AI agent access (MCP)**: Exposing structured local queries with explicit client approval rather than forcing cloud uploads.
7. **Pause/resume controls & do-not-track blocklist**: Providing quick pause/resume tracking (with optional auto-resume duration presets) and a local app/domain blocklist enforced via drop-at-capture so private sessions and excluded apps or domains never enter SQLite or exports.

---

## 2. Concrete Gaps Where TimeFloo Can Beat Timing

| Dimension | Timing.app Limitation (from RE) | TimeFloo Advantage | Target Phase | Verification Signal |
|---|---|---|---|---|
| **Tracking engine** | Does not import `NSWorkspace.didActivateApplicationNotification`; inferred timer polling + Space triggers. | Pure **event-driven** macOS observer (`didActivateApplicationNotification` + active Space + lock/sleep/wake) with zero idle polling loops. | Phase 1 | Daemon CPU stays near ~0% when idle; app switch latency <100 ms. |
| **OS permission friction** | Heavy reliance on `AXUIElement` triggers macOS 27.3's alarming **"System & App Protection Override"** warning + persistent blue menu-bar indicator. | **Zero required permissions** for core tracking. AX window-title/document extraction is strictly opt-in and off by default inside the dedicated `Privacy & Optional Sensors` sheet ([MACOS_UI_SHELL_SPEC.md](MACOS_UI_SHELL_SPEC.md)). | Phase 1 | First-run onboarding succeeds with 0 TCC dialogs for core app-time tracking. |
| **Privacy & telemetry** | Ships `Sentry.framework` (8.4 MB) across processes; cloud sync is **not E2EE**; AI summaries require cloud sync and send usage data to `api.openai.com` / `app.openpipe.ai`. | **Local-first, zero third-party telemetry, zero mandatory cloud account**. Optional sync must be **E2EE-only** (user-controlled key). AI insights default to local/BYOK or opt-in MCP. | Phase 0–2 | Zero outbound network calls by default; no crash/analytics SDK linked. |
| **Footprint & architecture** | ~155 MB bundle combining `RxSwift`, `GRPC`, `SwiftProtobuf`, `Sentry`, `WebKit`, `Appscript`, and `TimingLegacy`. | Lean native Swift (`Swift Concurrency` + `Observation` + SQLite WAL) with a pure `TimeFlooCore` package and minimal menu-bar daemon. | Phase 1 | Small headless core + sub-20 MB macOS app target (no `RxSwift`/`GRPC`/`Sentry`). |
| **Rule transparency & audit** | Rule predicates stored as opaque `BLOB`s; auditing shadowed/dead rules leans heavily on external MCP prompts. | **Human-readable, JSON-serializable rule AST** (version-controllable, import/exportable) with built-in deterministic **dry-run diff** and **dead/shadowed rule diagnostics**. | Phase 1 | Rules round-trip cleanly via JSON; unit tests cover precedence and dead-rule detection. |
| **Local MCP & automation** | Local HTTP MCP (`127.0.0.1:8463/mcp`) gated behind paid tier; **omits report export and saved filter tools**. | **Free, ungated local MCP + CLI** sharing one query layer with full parity: activities, projects, rules, saved filters, summaries, and file exports (`CSV`/`JSON`/`Markdown`/`HTML`). | Phase 2 | MCP/CLI expose identical filter and export operations with zero subscription gates, and HTML exports pass WCAG 2.2 AA checks per [ACCESSIBILITY_CONTRACT.md](ACCESSIBILITY_CONTRACT.md). |
| **Browser tracking resilience** | Relies on fragile per-app `Appscript` AppleEvent bridges; no companion browser extension; Firefox falls back to AX scraping. | Modular `DetailExtractor` protocol with honest degradation: works with app-level tracking alone, plus optional clean companion extension path later instead of monolithic `Appscript`. | Phase 2+ | Core tracking works identically when browser extractors are disabled or denied. |
| **Cross-platform ingestion** | Mobile tracking relies heavily on fragile Apple Biome `SEGB v2` parsing (hours of lag, no mobile Safari URLs, breaks on OS updates). | Open, documented **`schema/v1/` import contract** supporting native macOS, iOS, and HarmonyOS ingest batches cleanly alongside optional best-effort OS imports. | Phase 0–3 | Multi-device `ImportBatch` JSON validates against `schema/v1/` and imports idempotently. |
| **Accessibility (WCAG 2.2 AA)** | *Planned / Unverified baseline*: No published WCAG 2.2 AA contract for exported HTML reports or cross-platform UI controls in our clean-room baseline. | **WCAG 2.2 Level AA by default** for exported HTML reports and native UIs via one shared `TimeFlooCore` HTML template builder and reusable SwiftUI/ArkUI accessible wrappers ([ACCESSIBILITY_CONTRACT.md](ACCESSIBILITY_CONTRACT.md)), without requiring macOS `AXUIElement` permissions. | Phase 1–4 | Automated HTML tests verify `lang`, `<title>`, landmarks/tables, contrast, and semantics; native UI PRs verify keyboard access, visible focus, and screen-reader name, role, and value. |

---

## 3. Anti-Patterns to Explicitly Avoid

1. **Opaque binary blobs for user rules or filters** — always prefer versioned JSON/AST schemas so users own and can audit their configuration.
2. **Polling `frontmostApplication` on a timer** — rely on OS workspace notifications and only sample idle time when needed.
3. **Mandatory cloud accounts for local intelligence** — AI summaries, categorization suggestions, and MCP access should work strictly against local data first.
4. **Silent telemetry or bundled crash SDKs** — avoid shipping third-party analytics/Sentry frameworks in a privacy-first tracker.
5. **Requiring Full Disk Access or Accessibility on launch** — treat deep sensors as explicit, reversible opt-ins with clear explanations of what macOS warning sheet will appear (specified in [MACOS_UI_SHELL_SPEC.md](MACOS_UI_SHELL_SPEC.md)).
