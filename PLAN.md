# TimeFloo — Work Plan & Cross-Platform Architecture

> Independent, open-source, local-first activity & screen-time tracker — starting with **macOS**, with a normalized `schema/v1/` contract designed for **iOS** and **HarmonyOS** ingestion. See [COMPLIANCE.md](COMPLIANCE.md) for independence, trademark, and clean-room boundaries.

## 1. Product Positioning & Non-Negotiables

- **Core value**: Automatic, effortless activity tracking inspired by clean timeline workflows (projects/rules, away-return prompts, manual timers, local exports, local MCP), **without** invasive defaults, third-party telemetry, or non-E2EE cloud sync.
- **Privacy defaults**:
  - Local-first storage (`SQLite` WAL mode).
  - Full URLs, query parameters, window titles, and document paths are **off by default** (and if ever offered via opt-in, clearly separated from core tracking with honest consent copy — never claim "never read" if transiently inspected in memory).
  - Zero third-party crash/analytics SDKs and zero mandatory cloud accounts or cloud LLM summarization.
- **Multi-platform reality** (see [docs/PLATFORM_FEASIBILITY.md](docs/PLATFORM_FEASIBILITY.md)):
  - **macOS** can capture real-time app/idle/opted-in-domain timelines directly with zero sensitive TCC prompts.
  - **iOS** and **HarmonyOS** restrict third-party apps from reading system-wide usage of other apps without privileged entitlements. TimeFloo separates **Core Domain + Ingestion Schema** (`schema/v1/`) from **Platform Collectors** and treats user-controlled imports (Shortcuts JSON, on-device screenshot OCR, manual timers) as first-class data sources.

## 2. How TimeFloo Surpasses Timing

Clean-room findings from [docs/TIMING_REVERSE_ENGINEERING.md](docs/TIMING_REVERSE_ENGINEERING.md) and [docs/TIMING_UX_GAPS.md](docs/TIMING_UX_GAPS.md) identify nine concrete dimensions where TimeFloo improves on Timing.app (2027.1, build 616).

| Dimension | Timing.app Limitation (Observed / Inferred) | TimeFloo Advantage | Verification Signal |
|---|---|---|---|
| **Tracking engine** | *Observed*: `NSWorkspace.didActivateApplicationNotification` is not imported; *inferred*: timer-driven `frontmostApplication` polling plus Space-change triggers. | Pure **event-driven** observer (`didActivateApplicationNotification` + active Space + lock/sleep/wake) with zero idle polling loops. | Near-zero idle CPU wakeups; app-switch capture latency <100 ms. |
| **OS permission friction** | *Observed*: relies on `AXUIElement` (and `CGWindowListCopyWindowInfo` fallback). On macOS 27.3, Accessibility is renamed *"System & App Protection Override"* with a heavy warning sheet and persistent blue menu-bar indicator. | **Zero required permissions** for core app-time tracking. Accessibility title/path extraction is strictly opt-in, off by default, and excluded from onboarding. | First-run onboarding completes with 0 TCC dialogs. |
| **Privacy, sync & AI** | *Observed*: ships `Sentry.framework` (8.4 MB) across processes; non-E2EE gRPC sync (`web.timingapp.com`); AI summaries require a sync account and reference `api.openai.com` / `app.openpipe.ai`. | **Zero third-party telemetry** (no Sentry/analytics SDK), **no mandatory cloud account**. Optional sync must be **E2EE-only**. AI workflows run via local/BYOK or opt-in local MCP. | Zero outbound network traffic by default; no crash/telemetry SDK linked. |
| **Footprint & stack** | *Observed*: ~155 MB bundle combining `RxSwift`/`RxCocoa`/`RxRelay`, `GRPC`, `SwiftProtobuf`, `swift-nio`, `Sentry`, `WebKit`, `Appscript`, and `TimingLegacy`. | Lean native Swift (`Swift Concurrency` + `Observation` + SQLite WAL) with a pure, platform-agnostic `TimeFlooCore` package and minimal menu-bar daemon. | Headless `TimeFlooCore` builds with zero `AppKit`/`SwiftUI` imports; small app target. |
| **Rule transparency & audit** | *Observed*: rule and filter predicates are stored as opaque binary `BLOB`s. | **Human-readable, JSON-serializable rule AST** (version-controllable, import/exportable) with built-in deterministic **dry-run diff** and **dead/shadowed rule diagnostics**. | Rules round-trip cleanly through JSON; unit tests verify precedence and dead-rule detection. |
| **Local MCP & CLI parity** | *Observed*: local Streamable HTTP MCP (`127.0.0.1:8463/mcp`) and cloud MCP are gated behind a paid tier and **omit report export and saved filter tools**. | **Free, ungated local MCP + CLI** sharing one query layer with full parity: activities, projects, rules, saved filters, summaries, and file exports (`CSV`/`JSON`/`Markdown`/`HTML`). | CLI and MCP expose identical filter and export operations with zero subscription gates, and HTML exports pass WCAG 2.2 AA checks per [docs/ACCESSIBILITY_CONTRACT.md](docs/ACCESSIBILITY_CONTRACT.md). |
| **Browser tracking resilience** | *Observed*: relies on per-app `Appscript` AppleEvent bridges; no companion browser extension; Firefox has no dedicated AppleEvent extractor (*inferred* AX fallback). | Modular `DetailExtractor` protocol with honest degradation: core tracking works identically when extractors are disabled/denied, with room for an optional companion extension later. | Disabling or denying browser extraction leaves app-level timeline tracking unaffected. |
| **Cross-platform ingestion** | *Observed*: mobile history relies on fragile Apple Biome `SEGB v2` / legacy SQLite parsing (hours of lag, no mobile Safari URLs, short retention). | Open, documented **[`schema/v1/`](schema/v1/) import contract** supporting native macOS, iOS, and HarmonyOS `ImportBatch` ingestion alongside optional best-effort OS imports. | Multi-device `ImportBatch` JSON validates against `schema/v1/` and deduplicates idempotently. |
| **Accessibility (WCAG 2.2 AA)** | *Planned / Unverified baseline*: No published WCAG 2.2 AA contract for exported HTML reports or cross-platform UI controls in our clean-room baseline. | **WCAG 2.2 Level AA by default** for exported HTML reports and native UIs via one shared `TimeFlooCore` HTML template builder and reusable SwiftUI/ArkUI accessible wrappers ([docs/ACCESSIBILITY_CONTRACT.md](docs/ACCESSIBILITY_CONTRACT.md)), with zero reliance on macOS `AXUIElement` tracking permissions. | Automated HTML tests verify `lang`, `<title>`, landmarks/tables, contrast, and semantics; native UI PRs verify keyboard access, visible focus, and VoiceOver/screen-reader name, role, and value. |

## 3. Target Architecture

```mermaid
flowchart TB
  subgraph Collectors["Platform Collectors & Importers"]
    MAC["macOS Native Collector\n(NSWorkspace notifications, CGEventSource,\nIOPMCopyAssertionsByProcess, opt-in hostnames)"]
    IOS_IMP["iOS Bridge\n(Shortcuts JSON / Vision OCR /\nOptional DeviceActivityReport tab)"]
    HOS_IMP["HarmonyOS Bridge\n(usageStatistics if eligible /\nScreenshot OCR / Manual timers)"]
    MANUAL["Manual Timers & Away Prompts\n(All Platforms)"]
  end

  subgraph Core["TimeFlooCore (Pure Swift, Platform-Agnostic)"]
    DTO["Normalized Contracts (schema/v1/)\n(ActivitySession, DailyUsageSummary, ImportBatch)"]
    RULE["Project Hierarchy & JSON Rule Engine\n(Dry-run diff + Dead/shadowed rule audit)"]
    DB["Local SQLite (WAL)\nDevice, Application, AppActivity,\nTaskActivity, Project, Filter, ImportBatch"]
    EXP["Unified Query, Export & Local Interfaces\n(CSV, JSON, Markdown, HTML, CLI, 127.0.0.1 MCP)"]
  end

  MAC --> DTO
  IOS_IMP --> DTO
  HOS_IMP --> DTO
  MANUAL --> DTO
  DTO --> RULE
  RULE --> DB
  DB --> EXP
```

### Normalized Core Schema ([`schema/v1/`](schema/v1/))

All cross-platform entities are defined as JSON Schema (Draft 2020-12) contracts under [`schema/v1/`](schema/v1/):

- [`activity-session.schema.json`](schema/v1/activity-session.schema.json) — `Device`, `Application`, `Project`, `Filter`, `AppActivity`, and `TaskActivity`.
- [`predicate-ast.schema.json`](schema/v1/predicate-ast.schema.json) — Versioned boolean predicate AST profiles (`RuleSpec` for deterministic project rules and `FilterSpec` for saved timeline/report queries).
- [`daily-summary.schema.json`](schema/v1/daily-summary.schema.json) — `DailyUsageSummary` and `DailyEntry` for privacy-preserving daily totals and OCR/Shortcut imports, with optional `reviewStatus` (`unverified`, `needs_review`, `verified`, `rejected`) and bounded `ocrMetadata` (`confidence` in `0.0`–`1.0`, single-line `rawTextExcerpt` with app labels and duration tokens only).
- [`import-batch.schema.json`](schema/v1/import-batch.schema.json) — `ImportBatch` envelope keyed on `(deviceID, source, fileHash)` (SHA-256) for idempotent re-imports, with optional `replacementMode` (`append`, `replace_by_day`, `dry_run`) and `supersedesBatchID` for atomic `(deviceID, source, date)` snapshot replacement and auditability.
- [`tracking-policy.schema.json`](schema/v1/tracking-policy.schema.json) — Local-only `TrackingPolicy` contract (`trackingState`, nullable `pausedAt`/`resumeAt`, `blockedAppIdentifiers`, `blockedDomains`) enforced via drop-at-capture so excluded apps/domains never enter SQLite or cross-device exports.

> **Privacy invariant**: `domain`, `title`, and `path` remain nullable; default macOS tracking stores only `applicationID` (plus optional hostname-only `domain` when opted in). Full URLs and query strings are never persisted in default mode.

## 4. Execution-Ready Milestone Roadmap (Stitch Loop Friendly)

Each task below is intentionally **small, self-contained, and verifiable** so automated loops (e.g., Stitch Loop) or human contributors can ship one PR per item.

### Phase 0 — Decisions, Compliance & Schema Contract
- [x] Initialize repository, MIT `LICENSE`, `COMPLIANCE.md`, `AGENTS.md`, and `.gitignore`.
- [x] Publish clean-room research ([docs/TIMING_REVERSE_ENGINEERING.md](docs/TIMING_REVERSE_ENGINEERING.md)), gap synthesis ([docs/TIMING_UX_GAPS.md](docs/TIMING_UX_GAPS.md)), and multi-platform feasibility ([docs/PLATFORM_FEASIBILITY.md](docs/PLATFORM_FEASIBILITY.md)).
- [x] Lock initial JSON Schema contracts in [`schema/v1/`](schema/v1/) (validated with `python3 -m json.tool`).
- [ ] Confirm primary stack & distribution defaults:
  - **Recommended**: Pure Swift `TimeFlooCore` package + `SwiftUI`/`AppKit` macOS direct-release app (non-sandboxed Hardened Runtime), consuming `schema/v1/` for future iOS (SwiftUI) and HarmonyOS (ArkTS) companions.
  - **Sync decision**: User-controlled local folder / WebDAV / Syncthing (cross-platform including HarmonyOS) vs. optional iCloud Drive (Apple-only). Any remote sync must be E2EE-only.

### Phase 1 — `TimeFlooCore` & macOS MVP (Zero Required TCC)
1. **Swift Package Skeleton (`TimeFlooCore`)**
   - *Scope*: Add `Package.swift` with pure `TimeFlooCore` library target (zero `AppKit`/`SwiftUI` imports) and `TimeFlooCoreTests`.
   - *Verify*: `swift test -j 4` passes on macOS.
2. **Domain Models & `schema/v1/` Codable Parity**
   - *Scope*: Implement `Codable` Swift structs for `Device`, `Application`, `Project` (including optional nullable `icon` semantic token and `pattern` enum with backward-compatible decoding when omitted), `Filter`, `AppActivity`, `TaskActivity`, `DailyUsageSummary` / `DailyEntry` (including optional `reviewStatus` and bounded `ocrMetadata` with backward-compatible defaults), `ImportBatch` (including optional `replacementMode` defaulting to `"append"` and nullable `supersedesBatchID`), local `TrackingPolicy`, and the structured `RuleSpec` / `FilterSpec` AST types (mapping `Project.ruleSpec` and `Filter.filterSpec` directly to Swift `Codable` AST models rather than raw JSON strings), with nullable `endAt` (`Date?`) on `AppActivity` and `TaskActivity` that explicitly serializes `"endAt": null` for open sessions and running timers. Add a shared, pure, platform-agnostic `ProjectPresentation` model and relative-luminance WCAG 2.2 contrast helpers in `TimeFlooCore` (zero `AppKit`/`SwiftUI` imports, zero third-party color/icon libraries) that select a deterministic fallback `pattern` and neutral semantic `icon` when `icon` or `pattern` is `null`, and compute/validate contrast-safe foreground text (`>= 4.5:1` for normal text per SC 1.4.3 / G18) and non-text border/fill/icon colors (`>= 3:1` per SC 1.4.11 / G207) against both light and dark surface backgrounds.
   - *Verify*: Round-trip unit tests decode/encode both legacy (without `icon`/`pattern`, `replacementMode`/`supersedesBatchID`, or `reviewStatus`/`ocrMetadata`) and extended fixture JSON matching `schema/v1/*.schema.json` (including `predicate-ast.schema.json` and `tracking-policy.schema.json`), including active (`endAt: null`) and completed (`endAt` ISO-8601) records; deterministic unit tests verify fallback `pattern` and neutral `icon` assignment when `null`, relative-luminance contrast validation (4.5:1 text for SC 1.4.3 / G18; 3:1 non-text for SC 1.4.11 / G207) on light and dark surfaces, and contrast-safe foreground/border selection.
3. **SQLite WAL Store**
   - *Scope*: Implement local SQLite store (`WAL` mode, `foreign_keys = ON`, migrations) for normalized entities + soft-delete flags + `ImportBatch` unique constraint on `(deviceID, source, fileHash)` (returning a clean no-op for identical file re-imports) alongside `replacement_mode` and `supersedes_batch_id` audit columns (retaining superseded `ImportBatch` metadata rather than deleting prior batches), serializing `ruleSpec` and `filterSpec` to canonical JSON only at the SQLite persistence boundary. Enforce an active snapshot unique constraint on `daily_usage_summary` over `(deviceID, source, date)` (`WHERE is_deleted = 0`) so `replace_by_day` atomically replaces the prior daily snapshot in one transaction and links `supersedesBatchID` to the superseded batch while preventing silent overwrites of `verified` summaries without an explicit `replace_by_day` flag. Persist optional `review_status`, `ocr_confidence`, and bounded `ocr_raw_text_excerpt` columns on daily summaries and entries, defaulting OCR entries below the configured confidence threshold to `needs_review` and excluding `needs_review`, `unverified`, and `rejected` OCR entries from verified summary totals until marked `verified`, and support a non-mutating `dry_run` preview returning added dates, replaced dates, duration deltas, and flagged OCR entries. Use nullable `end_at` columns on `app_activity` and `task_activity` with partial unique constraints enforcing at most one non-deleted open `TaskActivity` (`WHERE end_at IS NULL AND is_deleted = 0`) and at most one non-deleted open `AppActivity` per `deviceID` (`WHERE end_at IS NULL AND is_deleted = 0`) to prevent duplicate running timers or sessions after crashes. Historical importers consuming `ImportBatch.activities` must reject or flag unexpected `endAt: null` rows so partial exports do not create orphaned active timers.
   - *Verify*: Unit tests cover CRUD, WAL mode pragma check, canonical AST persistence round-trips, partial unique constraint enforcement for active rows, rejection/flagging of `endAt: null` in historical `ImportBatch` imports, idempotent `(deviceID, source, fileHash)` no-op re-imports, atomic `replace_by_day` `(deviceID, source, date)` replacement with `supersedesBatchID` audit retention, non-mutating `dry_run` preview output, and OCR confidence-threshold flagging (`needs_review` excluded from verified totals until marked `verified`).
4. **JSON Rule Engine + Dry-Run & Dead-Rule Audit**
   - *Scope*: Evaluate structured `RuleSpec` and `FilterSpec` ASTs (`predicate-ast.schema.json`) directly from `Project.ruleSpec` and `Filter.filterSpec` (supporting `applicationIdentifier`, hostname-only `domain`, optional `title`/`path`, `platform`, `source`, and `FilterSpec` query fields), with priority ordering, retroactive re-application preview (dry-run diff), dead/shadowed rule detection, and canonical JSON serialization only at the SQLite persistence boundary. Retroactive rule runs must skip `AppActivity` records with `projectAssignmentSource` set to `"manual"` (including explicit manual unassignment where `projectID` is `null`) unless the user explicitly requests a forced overwrite, keep `ruleID` as `null` when `projectAssignmentSource` is `"manual"` or `"unassigned"`, and report skipped manual overrides and prior `ruleID` transitions alongside project changes in dry-run diffs.
   - *Verify*: Unit tests cover match precedence, hostname-only normalization, AST depth limits, dry-run non-mutation, skipped manual-override preservation (including manual `projectID == null`), `ruleID` transition reporting, and shadowed-rule reporting.
5. **Idle Coalescing, Tracking Policy & Session Merger**
   - *Scope*: Pure logic to close/split `AppActivity` spans on idle, sleep, lock, screensaver, and pause transitions, with configurable coalescing gap, never-idle app exclusion list, and drop-at-capture `TrackingPolicy` enforcement (close the active `AppActivity` span immediately on pause, drop events matching `blockedAppIdentifiers` or `blockedDomains`—including subdomain suffixes—in memory before persistence, and auto-resume once `resumeAt` has elapsed). Define startup crash recovery so the daemon closes stale open `AppActivity` rows (`end_at IS NULL`) at `Device.lastSeenAt` or the idle boundary while preserving an open `TaskActivity` manual timer for the UI and local MCP.
   - *Verify*: Deterministic `TimeFlooCoreTests` unit tests cover rapid app switches, short micro-breaks, lock/unlock, never-idle exclusions, pause span closure, expired `resumeAt` recovery, bundle identifier matching, subdomain suffix matching, and startup crash recovery (closing stale open `AppActivity` rows while preserving an open `TaskActivity` timer).
6. **Event-Driven macOS Tracker Daemon**
   - *Scope*: `NSWorkspace.didActivateApplicationNotification`, active Space change, `NSWorkspace` sleep/wake, distributed lock/screensaver notifications, and `CGEventSource` / `IOPMCopyAssertionsByProcess` idle checks (zero tight polling). Enforce `TrackingPolicy` drop-at-capture in memory, schedule a single one-shot timer for `resumeAt` when paused with an expiry, and check the stored `resumeAt` timestamp on system wake so tracking resumes automatically if the Mac slept past `resumeAt`.
   - *Verify*: Integration smoke test confirms event capture with 0 TCC dialogs, near-zero idle CPU, in-memory drop of blocked events, and one-shot / wake-based `resumeAt` auto-resume without polling.
7. **Unified CLI & Local Export (`CSV` / `JSON` / `Markdown` / `HTML`)**
   - *Scope*: Minimal CLI querying `TimeFlooCore` directly (summary by day/project/app with report filtering and badging for `needs_review` and `unverified` OCR entries so unconfirmed parses never silently corrupt verified totals, saved filter evaluation, rule dry-run audit, export to `CSV`/`JSON`/`Markdown`/`HTML` via a single headless HTML report template builder in `TimeFlooCore`), local tracking policy commands (`pause`, `resume`, `status`, and `blocklist`), plus configurable data-retention pruning.
   - *Verify*: Automated CLI and `TimeFlooCoreTests` checks validate exported `CSV`/`JSON`/`Markdown`/`HTML` output on fixture SQLite DBs (including exclusion/badging of `needs_review` and `unverified` OCR rows from verified totals), including WCAG 2.2 Level AA checks (`lang`, descriptive `<title>`, semantic landmarks/tables, contrast tokens, focus visibility, and accessible control names) per [docs/ACCESSIBILITY_CONTRACT.md](docs/ACCESSIBILITY_CONTRACT.md), and verify `pause`, `resume`, `status`, and `blocklist` policy updates.
8. **macOS Menu-Bar & Main Window UI Shell**
   - *Scope*: Lightweight `SwiftUI` + `AppKit` shell (`LSUIElement` menu-bar toggle with pause/resume control and duration presets + main window) built on shared accessible SwiftUI wrapper components: Today timeline, Daily/Weekly summary, Manual timer (start/stop/edit backed by persisted `TaskActivity` with `endAt: null` so active timers survive restarts/crashes and stay consistent with Phase 2 local MCP), Project & Rule editor (with optional semantic icon/pattern pickers, WCAG 2.2 contrast warnings when custom hex colors fail 4.5:1 text or 3:1 non-text contrast on light/dark surfaces, and dry-run preview), local blocklist settings, and Export/Retention settings. Reuse one shared accessible project badge and timeline bar component per client surface (SwiftUI badge/bar, HTML export template with inline SVG `<pattern>` and `forced-colors` support, and future HarmonyOS ArkUI badge/bar) driven by `TimeFlooCore`'s `ProjectPresentation`, always pairing color with `Project.title` (SC 1.4.1 / G14, G182), semantic icon, and fill pattern (G111) while hiding decorative icons/patterns from assistive technology (`aria-hidden="true"` / `.accessibilityHidden(true)`).
   - *Verify*: `swift build -j 4` / app build succeeds with no `RxSwift`/`GRPC`/`Sentry` or third-party color/icon dependencies and 0 onboarding TCC prompts (no default-on `AXUIElement`); automated UI and HTML export checks verify every rendered project badge, chart series, and timeline block pairs color with `Project.title`, icon, and pattern (SC 1.4.1 / G14, G111, G182), meets 4.5:1 text contrast (SC 1.4.3 / G18) and 3:1 non-text contrast (SC 1.4.11 / G207) across light and dark themes, warns on low-contrast hex colors in the Project editor, and exposes `Project.title` once to screen readers with decorative icons/patterns hidden; UI passes WCAG 2.2 Level AA verification (full keyboard operability, visible focus indicators, VoiceOver programmatic name/role/value, and light/dark contrast) per [docs/ACCESSIBILITY_CONTRACT.md](docs/ACCESSIBILITY_CONTRACT.md).

### Phase 2 — Workflow Polish, Isolation & Ungated Local MCP
- [ ] Non-modal **"What did you do while away?"** prompt on idle/lock return with coalescing thresholds. *Verify*: Prompt actions are keyboard-operable without focus traps, display visible focus indicators, and expose VoiceOver name/role/value via shared SwiftUI wrappers per [docs/ACCESSIBILITY_CONTRACT.md](docs/ACCESSIBILITY_CONTRACT.md).
- [ ] Opt-in browser **hostname** `DetailExtractor` (static timeout-guarded script bridge; transient in-memory read documented honestly; graceful no-op when denied; handle incognito/Private caveats; when denied or returning no hostname, `blockedDomains` rules fail closed only for matching `blockedAppIdentifiers` and otherwise leave app-level tracking intact).
- [ ] Optional **XPC helper isolation** for `DetailExtractor` calls so hung/crashing target apps never stall the tracker daemon.
- [ ] Calendar (`EventKit`) overlay & optional meeting/call detection (`CoreAudio` / `CoreMediaIO` / power assertions).
- [ ] **Ungated local read-only MCP server** on `127.0.0.1` with explicit client approval, sharing the exact CLI query layer (full parity: activities, projects, rules, saved filters, summaries, and file exports including `HTML`). *Verify*: MCP HTML exports reuse the single `TimeFlooCore` HTML template builder and pass the same automated WCAG 2.2 Level AA checks as CLI exports per [docs/ACCESSIBILITY_CONTRACT.md](docs/ACCESSIBILITY_CONTRACT.md).
- [ ] Optional AppleScript dictionary (`.sdef`), `timefloo://` URL scheme, and App Intents / Focus Filter support.
- [ ] *Strictly optional & off by default*: opt-in `AXUIElement` window-title / document-path extractor with clear warning copy about macOS 27.3's *"System & App Protection Override"* sheet.

### Phase 3 — iOS Extension & Cross-Device Merge
- [ ] Document and test an **iOS Shortcuts** daily JSON export template targeting [`schema/v1/import-batch.schema.json`](schema/v1/import-batch.schema.json) with `replacementMode: "replace_by_day"` for same-day re-exports and `"dry_run"` preview support (verify stock *"Get App & Website Activity"* action on a real iOS device).
- [ ] Build macOS **Import Pipeline** inside local-first `TimeFlooCore` with idempotent `(deviceID, source, fileHash)` deduplication (clean no-op for identical files), atomic `(deviceID, source, date)` snapshot replacement when `replacementMode: "replace_by_day"` is selected (recording `supersedesBatchID` for auditability without deleting prior batch metadata and never silently overwriting `verified` summaries without an explicit `replace_by_day` flag), non-mutating `dry_run` previews (added dates, replaced dates, duration deltas, and flagged OCR entries), and on-device **Vision OCR** parsing of iOS Screen Time screenshots attaching `ocrMetadata` (`confidence` in `0.0`–`1.0` and short bounded `rawTextExcerpt` storing only app labels and duration tokens—no full URLs, query parameters, or private window content) and `reviewStatus` (entries below the configured confidence threshold default to `needs_review` and stay excluded from verified totals until marked `verified`). *Verify*: Unit tests cover identical-file no-op, same-day `replace_by_day` replacement with `supersedesBatchID` linking and zero duplicate duration inflation, non-mutating `dry_run` preview output, and OCR confidence-threshold flagging and review-status filtering.
- [ ] Evaluate optional **iOS Companion App** (manual timers, project tagging, sync, optional display-only `DeviceActivityReport` tab — note raw extraction is unavailable outside EU DMA). *Verify*: Companion views reuse shared accessible SwiftUI wrappers and pass WCAG 2.2 Level AA checks (VoiceOver programmatic name/role/value, Full Keyboard Access operability, visible focus, and light/dark contrast) per [docs/ACCESSIBILITY_CONTRACT.md](docs/ACCESSIBILITY_CONTRACT.md).

### Phase 4 — HarmonyOS Extension
- [ ] Verify target HarmonyOS distribution channel and `@ohos.resourceschedule.usageStatistics` eligibility (`ohos.permission.BUNDLE_ACTIVE_INFO` `system_basic` restriction) on a real HarmonyOS NEXT device/SDK.
- [ ] Build HarmonyOS companion (ArkTS / ArkUI) consuming [`schema/v1/`](schema/v1/): manual timers, project quick-switch, screenshot OCR import fallback, and user-controlled sync (WebDAV / LAN / encrypted file export). *Verify*: Companion screens reuse shared accessible ArkUI wrappers and pass WCAG 2.2 Level AA checks (screen-reader programmatic name/role/value, keyboard/focus navigation, visible focus, and contrast) per [docs/ACCESSIBILITY_CONTRACT.md](docs/ACCESSIBILITY_CONTRACT.md).

### Phase 5 — Optional Experimental Sources (Never Core Dependencies)
- [ ] Re-evaluate opt-in macOS Biome `SEGB v2` folder-grant importer **only** if users explicitly request retrospective pre-install history (high OS-breakage risk).

## 5. Explicitly Out of Scope (No-Go)

- Relying on native macOS `DeviceActivity` / `FamilyControls` / `ManagedSettings` for custom charts (unavailable on macOS through SDK 27.3).
- Requiring Full Disk Access (`knowledgeC.db`, `Biome`, `RMAdminStore-*.sqlite`, or browser `History.db`) for core functionality.
- Reading browser `History.db` directly (persists full URLs, query parameters, and titles).
- Mandatory cloud accounts, non-E2EE sync servers, third-party crash/analytics SDKs, or cloud LLM summarization of user activity data.
