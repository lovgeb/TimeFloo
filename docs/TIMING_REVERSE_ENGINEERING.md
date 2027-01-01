# Timing.app (2027.1, build 616) Clean-Room Reverse Engineering Notes

> Verified read-only on `/Applications/Setapp/Timing.app` using Homebrew Node + `rea` v7.0.0 (`inspect-plist`, `inspect-signature`, `inspect-binary-hardening`), `otool`, `strings`, and static inspection of bundled metadata/resource manifests. No application files were modified, no Timing process was launched, and no personal user database rows were read.
>
> **Compliance note**: This document contains only high-level interoperability, architectural, and product research facts summarized in our own words. It omits proprietary documentation prose, raw symbol dumps, full `.sdef`/`.plist` dumps, and any licensing/DRM information. See [COMPLIANCE.md](../COMPLIANCE.md).

---

## 1. Bundle Footprint & Three-Process Architecture (Observed)

- **Version & Build**: `Timing.app`, `TimingHelper.app`, and `TimingInfoExtractorService.xpc` are all **2027.1 (build 616)**, universal `x86_64` / `arm64`, signed with `Developer ID Application: Timing Software GmbH (NDB5JK3DZG)`, `LSMinimumSystemVersion: 14.4`, built with **Xcode 27.3 / macOS 27.3 SDK**.
- **Total Bundle Size**: **~155 MB** (`TimingHelper.app` accounts for **~129 MB**).

| Component | Approx. Size | Role |
|---|---:|---|
| `Timing.app` (`Contents/MacOS/Timing`) | 19 MB | Main UI (`AppKit` + `SwiftUI` + `WebKit`). Frameworks are symlinks into `TimingHelper.app`. |
| `TimingHelper.app` (`Contents/MacOS/TimingHelper`) | 8.6 MB | Background daemon (`LSUIElement=true`), menu-bar item, AppleScript host, local MCP server. |
| `TimingInfoExtractorService.xpc` | 9.4 MB | Isolated XPC service (`ServiceType=Application`, `JoinExistingSession=true`, `RunLoopType=NSRunLoop`) linking `Appscript.framework` + `Sentry.framework` so hangs/crashes in target apps do not crash `TimingHelper`. |
| `TimingUI.framework` | 41 MB | UI layer linking `AVFoundation`, `CoreMedia`, `EventKit`, `IOKit`, `NaturalLanguage`, `Network`, `SwiftUI`, `Sparkle`, weak `FoundationModels`. |
| `TimingPackages.framework` | 36 MB | Bundled third-party stack: `GRPC`, `SwiftProtobuf`, `SQLite.swift`, `swift-nio` (`NIOPosix`/`NIOSSL`), `ZIPFoundation`, `DGCharts`, `MASShortcut`, `libxlsxwriter`. |
| `TimingDatabase.framework` | 9.3 MB | SQLite WAL persistence layer (`SQLite.swift`), schema & migration logic. |
| `Sentry.framework` | 8.4 MB | Crash/telemetry SDK linked into main app, helper, XPC service, and internal frameworks. |
| `RxSwift` + `RxCocoa` + `RxRelay` | ~3.4 MB | Legacy reactive programming dependency across UI/database/helper. |
| `Sparkle.framework` | 2.3 MB | Auto-updater framework. |
| `TimingIntegrations.framework` | 1.6 MB | `Contacts`, `EventKit`, Screen Time Biome/legacy importers. |
| `TimingLegacy.framework` | 1.2 MB | Legacy migration/compatibility code. |

- **No browser extensions or widgets**: Zero `.appex`, `.crx`, `.xpi`, `.safariextz`, or `NativeMessaging` manifests in the bundle.

---

## 2. Binary Hardening, Entitlements & Permissions (Observed via `rea`)

All three Mach-O executables are **non-sandboxed Hardened Runtime** binaries (`hardened_runtime: true`, no App Sandbox entitlement).

- **Mach-O hardening (`rea inspect-binary-hardening`)**:
  - `pie`: enabled (`MH_PIE`).
  - `allow_stack_execution`: disabled.
  - `stack_protector`: enabled (`___stack_chk_fail`).
  - `code_signature_present`: enabled (`LC_CODE_SIGNATURE`, valid `Developer ID` signatures across both `x86_64` and `arm64` slices).
  - `no_heap_execution` / `restrict_segment` / `encrypted`: disabled (standard for non-App-Store macOS binaries).
- **Entitlement isolation (`rea inspect-signature`)**:
  - `Timing.app`: Apple Events automation, Contacts (Address Book), Calendars, Associated Domains (`timingapp.com` / `web.timingapp.com` web credentials).
  - `TimingHelper.app`: Apple Events automation, Contacts, Calendars.
  - `TimingInfoExtractorService.xpc`: Apple Events automation **only** (good least-privilege boundary for extraction).
- **Declared `NS*UsageDescription` keys (`rea inspect-plist`)**:
  - Apple Events, Calendars (full + legacy), Contacts, Reminders (full + legacy; main app declares full, helper declares legacy), User Notifications.
  - No Accessibility or Screen Recording usage description keys (macOS prompts via TCC when those APIs are called).

### Critical OS UX Finding: macOS 27.3 Accessibility Permission Rename
Timing 2027.1's bundled documentation notes that **macOS 27.3 renamed Accessibility to "System & App Protection Override"** (27.0–27.2 used "Device Control and Data Access"). Granting it triggers a high-friction red stop-sign warning sheet listing broad capabilities, requires password authorization, and shows a **persistent blue indicator in the menu bar**. Furthermore, users must grant it to the helper process ("Timing Tracker"), not the main app.

**Design takeaway for TimeFloo**: Never require Accessibility (`AXUIElement`) or Screen Recording for core tracking or onboarding. Keep deep window-title/document-path extraction strictly optional and off by default.

---

## 3. Framework Coupling & Technical Debt (Observed)

Dynamic dependency inspection (`otool -arch arm64 -L`) shows tight coupling across the app:

- `TimingDatabase`, `TimingUI`, `TimingHelper`, and `Timing` all link `RxSwift`, `RxCocoa`, `RxRelay`, `Sentry`, and `TimingLegacy`.
- `TimingInfoExtractorService.xpc` isolates `Appscript.framework` (a legacy Objective-C/AppleEvent bridge), but also links `Sentry.framework`.
- `TimingPackages.framework` carries heavy networking/serialization dependencies (`GRPC`, `SwiftProtobuf`, `swift-nio`, `NIOSSL`) primarily to support Timing's cloud sync and local HTTP server.
- Note on `TimingMacros.framework`: referenced via `@rpath` in several Mach-O headers (likely macro expansion artifact or compile-time linkage; not shipped as a standalone framework directory inside `Contents/Frameworks/`).

---

## 4. Sensors & Tracking Mechanisms

### Frontmost Application Tracking
- **Observed**: `_NSWorkspaceDidActivateApplicationNotification` is **not imported** in `Timing`, `TimingHelper`, `TimingUI`, or `TimingDatabase`. `TimingHelper` imports `NSWorkspaceActiveSpaceDidChangeNotification`, references `frontmostApplication`, and embeds timer infrastructure.
- **Inferred**: Timer-driven polling of `frontmostApplication` paired with Space-change notifications (the exact polling interval cannot be confirmed from stripped binaries).
- **TimeFloo advantage**: Pure event-driven `NSWorkspace.didActivateApplicationNotification` + Space-change observers yields lower CPU wakeups and sub-second switch accuracy.

### Window Title, Document Path & Browser Extraction
- **Observed**: `TimingHelper` imports `AXUIElement` APIs (application/system-wide lookup, messaging timeout, reading title/URL/document/window attributes) plus `CGWindowListCopyWindowInfo` as a fallback (which triggers Screen Recording TCC).
- **Observed (`TimingInfoExtractorService.xpc` strings)**: Dedicated extractor classes exist for Chromium-family browsers (Chrome, Brave, Edge, Vivaldi, Opera, Chromium, Arc, Wavebox, Sidekick, etc., including incognito checks), Safari (legacy extractor), and Orion. **Firefox has no dedicated AppleEvent extractor** and relies on web-area title/URL accessibility attributes (*inferred* AX fallback). Additional extractors cover Finder, common mail clients (Mail, Spark, Airmail, Postbox, Outlook), Office apps, and several macOS editors/notes apps.
- **Weakness**: Relies heavily on brittle AppleEvent dictionaries and AX trees across dozens of third-party apps with no browser extension option.

### Idle, Lock, Screensaver & Away Prompts
- **Observed**: Uses `CGEventSourceSecondsSinceLastEventType`, `IOPMCopyAssertionsByProcess` (sleep/idle prevention assertions), `NSWorkspace` sleep/wake/session notifications, and distributed notifications for screen lock/unlock and screensaver state.
- **UX pattern**: Prompts users with a `"What did you do?"` dialog after configurable idle thresholds (coalescing nearby breaks, with never-idle app/URL exclusions and an option to ignore idle during detected calls).

### Calls, Meetings & Calendar Integration
- **Observed**: Call detection combines power-management meeting assertions (`Meeting`/`Call` detector references) with optional Call History database reading (`Contacts` lookup) and `EventKit` calendar/reminders integration.

---

## 5. Abstract Storage Architecture (`TimingDatabase.framework`, Observed)

Timing uses SQLite via `SQLite.swift` configured with **WAL mode**, `wal_autocheckpoint = 1000`, `foreign_keys = ON`, `fullfsync = 1`, `checkpoint_fullfsync = 1`, and `secure_delete = 1` on its chat store.

High-level relational entities (summarized without reproducing proprietary SQL):
- **Device**: local surrogate key, global unique identifier, hardware identifier bytes, display name.
- **Normalized Activity Dimensions**: lookup tables for `Application`, `Title`, and `Path` to deduplicate repeated strings.
- **AppActivity**: automatic activity spans (`start`/`end` timestamps, foreign keys to device, application, title, path, and optional project, plus soft-delete flag).
- **TaskActivity**: manual time entries (`start`/`end` timestamps, optional project, title, notes, soft-delete flag).
- **Project**: hierarchical tree (`parent` FK, display order), color, productivity score, serialized rule predicate blob, and separate rule evaluation order.
- **Filter**: hierarchical saved filters (`parent` FK, display order, title, serialized predicate blob).
- **Additional tables**: legacy `Rule`/`Task` tables, external `Event` / `EventSource` / `EventSourceTaskActivity` mapping tables, integration project mapping, a `chats` entry table, and a separate favicon cache SQLite database.

**Takeaway for TimeFloo**: Normalize `Application` / `Title` / `Path` and separate automatic `AppActivity` from manual `TaskActivity` — those are strong relational modeling patterns. However, store rule predicates in **human-readable, exportable JSON/structured AST** instead of opaque binary blobs.

---

## 6. Screen Time Importer (`TimingIntegrations.framework`, Observed)

- Includes **both** a **Biome `SEGB v2` binary parser** and a legacy SQLite query path.
- Uses a targeted folder picker grant (`NSOpenPanel`) for the Biome directory (with Full Disk Access fallback) rather than demanding FDA upfront.
- **Documented limitations** (summarized from Timing's own integration notes):
  - Cannot import mobile Safari URLs.
  - Sync lags behind real time by hours.
  - Cannot subtract idle time and may record brief background app refreshes.
  - Short retention window (~2–4 weeks).
  - Fragile against future Apple Screen Time storage changes.

---

## 7. Automation & Local MCP Surface (High-Level Summary, Observed)

- **AppleScript (`TimingHelper.sdef`)**: Exposes a single suite (`Timing Tracker Suite`) with **12 commands**, **5 classes**, and **5 enumerations** covering project CRUD, pause/resume tracking, time summary queries, timer start/stop, manual time entry creation, billing status updates, and report export (`Excel`, `CSV`, `HTML`, `JSON`; PDF commented out in scriptability).
- **URL Schemes (`rea inspect-plist`)**:
  - `timing2://` on `Timing.app` (project selection, Screen Time view).
  - `timing2helper://` on `TimingHelper.app` (start/stop timer, create/edit time entries).
- **MCP Server**:
  - Local Streamable HTTP server hosted inside `TimingHelper.app` on **`http://127.0.0.1:8463/mcp`** with client approval controls, plus a cloud-hosted companion server at `web.timingapp.com/mcp`.
  - High-level tool categories observed in bundled skill manifests:
    - Health & settings inspection.
    - Auto-tracked activity reads (hierarchy, timeline, slice, top-N stats, totals) and retroactive assignment.
    - Project CRUD and hierarchy restructuring.
    - Rule editing and rule re-application.
    - Manual time entries, active timers, and entry stats.
    - External integration events listing.
    - Context file store (`AGENTS.md`-style user notes + read-only references).
  - **Documented MCP limitations**:
    - Gated behind a paid subscription tier (expired licenses degrade the local server to read-only historical access).
    - No report generation or file export tools (`CSV`/`JSON`/`PDF`/`XLSX`).
    - No saved filter access for AI agents.

---

## 8. Cloud Sync, AI Summaries & Telemetry (Observed)

- **Cloud Sync**: Uses `GRPC` + `SwiftProtobuf` (`TimingPackages`) to sync with Timing's Frankfurt servers (`web.timingapp.com`). Data is encrypted in transit/at rest, **not end-to-end encrypted (E2EE)**.
- **AI Summaries**:
  - Requires a Timing Sync cloud account.
  - Observed external domains in `TimingUI.framework`: **`https://api.openai.com`** and **`https://app.openpipe.ai`** (in addition to `timingapp.com`, `web.timingapp.com`, `web-dev.timingapp.com`, and `calendar.google.com`).
  - Apple's on-device `FoundationModels.framework` is only weakly linked, while cloud LLM processing is used for the AI summaries feature.
- **Telemetry**: `Sentry.framework` (8.4 MB) is embedded across the main app, helper daemon, XPC service, and core frameworks.

---

## 9. Summary of Weaknesses & Technical Debt

| Area | Evidence Type | Issue |
|---|---|---|
| Frontmost app tracking | Observed absence of notification import + inferred polling | Relies on polling/`frontmostApplication` rather than event-driven `didActivateApplicationNotification`. |
| Accessibility friction | Observed (macOS 27.3 doc) | Triggers severe "System & App Protection Override" warnings & persistent menu-bar indicator. |
| Browser extraction | Observed (`Appscript` + missing Firefox extractor) | Brittle per-browser AppleEvents/AX scraping; no companion extension option. |
| Bundle & dependency bloat | Observed (`du` / `otool`) | ~155 MB footprint carrying `RxSwift`, `GRPC`, `SwiftProtobuf`, `Sentry`, `WebKit`, and `TimingLegacy`. |
| Privacy & E2EE | Observed (`GRPC` sync + `TimingUI` domains) | Sync is not E2EE; AI summaries require cloud sync and contact third-party LLM endpoints (`openai.com`, `openpipe.ai`). |
| MCP gating & gaps | Observed (bundled docs) | Paid-tier gating; omits report export and saved filter tools. |
| Opaque rule storage | Observed (`predicate BLOB`) | Binary rule blobs hinder user portability, diffing, version control, and rule auditing. |
| Screen Time fragility | Observed (`SEGB v2` + docs) | Unofficial Biome parsing lags hours, drops Safari URLs, and risks breaking on OS updates. |

---

## 10. Verification Caveats

- Swift symbols inside `Timing*` frameworks are stripped/obfuscated; conclusions rely strictly on dynamic imports, Mach-O metadata (`rea`), non-obfuscated ObjC/string markers, Info.plist/entitlements, bundled resource manifests, and high-level documentation facts.
- Exact `frontmostApplication` polling interval and exact Biome stream subpath string were **not** directly observed.
- No runtime profiling, network interception, or UI execution of `Timing.app` was performed.
