# TimeFloo macOS Split-Surface UI Shell & Privacy Sheet Specification

> Normative information architecture, zero-permission first-run experience, empty states, and opt-in sensor consent flow for TimeFloo's **macOS** desktop application (`SwiftUI` + `AppKit`, Phase 1–2 in [`PLAN.md`](../PLAN.md)).
>
> **Fact vs. planned boundary**: OS permission behavior cited for macOS 27.3 is *observed* in [`docs/PLATFORM_FEASIBILITY.md`](PLATFORM_FEASIBILITY.md) and [`docs/TIMING_REVERSE_ENGINEERING.md`](TIMING_REVERSE_ENGINEERING.md). All TimeFloo UI surfaces, copy, and state transitions below are *planned* normative requirements for Phase 1–2 implementation PRs.

## 1. Objectives & Surface Boundaries

TimeFloo separates glanceable status controls from deep daily triage, rule auditing, and privacy consent so first-run tracking starts immediately with **zero macOS TCC dialogs**.

| Surface | Role | Allowed Controls & Views | Explicitly Excluded |
|---|---|---|---|
| **Menu-Bar Popover (`LSUIElement`)** | Glanceable status & 1-click capture controls | Exactly **three controls**: (1) current tracking status (`Tracking <App> · <duration>`), (2) quick `TaskActivity` manual timer (`Start` / `Stop`), and (3) `Pause Tracking` / `Resume Tracking` (with optional duration presets). | Rule editors, project hierarchy trees, export forms, permission onboarding, or scrollable lists. |
| **Main Window (3-Tab Shell)** | Deep timeline triage, rule auditing, and local settings | Segmented 3-tab toolbar (**Today Timeline**, **Rules & Dry-Run Audit**, **Export & Retention**) plus a dedicated **Privacy & Sensors** toolbar button. | Blocking TCC setup modals on launch, cloud sync setup, third-party telemetry toggles, and Biome `SEGB v2` importers (Phase 1 out-of-scope). |
| **Privacy & Optional Sensors Sheet** | Explicit, reversible opt-in disclosures | Header (`Privacy & Optional Sensors`, `Local Only` badge) and two independent, **Off-by-default** opt-in cards (**Browser Hostnames** and **Window Titles & Paths**) with honest consent copy and non-blocking status badges. | Automatic launch presentation, bundled/forced multi-permission prompts, or internal API jargon in primary labels. |

### Layout & Copy Guardrails

- **Zero-TCC first launch**: Opening TimeFloo for the first time starts local app-level tracking immediately with **0 macOS permission dialogs** and never presents Accessibility or Full Disk Access onboarding steps (see [`PLAN.md`](../PLAN.md) and [`docs/TIMING_UX_GAPS.md`](TIMING_UX_GAPS.md)).
- **Separate automatic vs. manual records**: Automatic `AppActivity` spans and manual `TaskActivity` timer entries remain distinct records so raw automatic history is never overwritten.
- **Plain user language**: Primary UI labels, toggles, and banners must use plain user language and avoid exposing internal OS API names (`AXUIElement`, `NSWorkspace`, `CGEventSource`) in primary labels.
- **Two-click triage & timer target**: Users can start/stop a manual timer from the menu bar or assign an unassigned app to a `Project` on Today Timeline in **two clicks or fewer**.
- **Phase 1 out-of-scope surfaces**: Cloud sync setup, third-party telemetry toggles, and macOS Biome `SEGB v2` importers must not appear in Phase 1 UI surfaces.

## 2. Menu-Bar Popover (`LSUIElement`)

The menu-bar item shows a compact clock/status indicator with elapsed active duration (for example, `42m`) using tabular numerals. Clicking it opens a compact, non-scrolling popover containing exactly three controls separated by subtle hairlines:

1. **Current Tracking Status**: Live indicator dot plus current frontmost application name and elapsed duration (e.g., `Tracking Xcode · 42m`), or paused state (`Tracking Paused`) when `TrackingPolicy.trackingState == "paused"`.
2. **Quick Manual Timer (`TaskActivity`)**: Single row with `Manual Timer` label and `Start` / `Stop` action pill. Starting creates a persisted `TaskActivity` record with `"endAt": null` (so active timers survive restarts/crashes and stay consistent with CLI/MCP); stopping sets `endAt` without modifying any `AppActivity` span.
3. **Pause / Resume Tracking**: Toggles `TrackingPolicy.trackingState` between `active` and `paused` (closing the active `AppActivity` span immediately on pause via drop-at-capture policy).

The popover must fit all three controls at default macOS text sizes without vertical scrolling and must never embed rule editors or multi-step settings.

## 3. Main Window (3-Tab Shell)

The main window toolbar hosts:
- Native macOS window controls and `TimeFloo` title on the leading side.
- A centered 3-tab segmented control: **Today Timeline**, **Rules & Dry-Run Audit**, and **Export & Retention**.
- A trailing **Privacy & Sensors** button that opens the dedicated `Privacy & Optional Sensors` sheet (also reachable from the app menu).

### 3.1 Tab 1: Today Timeline

- **Calm App-Only Info Banner**: Directly beneath the toolbar, display a non-intrusive status strip when optional sensors are off:
  - Copy: `Local-only tracking active · 0 permissions required · App-only mode` alongside the current date.
  - When an optional sensor is denied or revoked, replace or supplement this strip with a non-blocking status badge (see Section 4.3) rather than an error modal.
- **Explicit Zero-Permission Empty State**: When `AppActivity` rows exist with `domain: null`, `title: null`, and `path: null` (matching [`schema/v1/activity-session.schema.json`](../schema/v1/activity-session.schema.json)), Today Timeline must render an explicit, reassuring app-only state rather than blank placeholders or missing-data errors:
  - Timeline blocks display the `Application` name, `Project` badge (color paired with `Project.title`, semantic icon, and fill pattern per [`docs/ACCESSIBILITY_CONTRACT.md`](ACCESSIBILITY_CONTRACT.md)), and tabular duration (`2h 15m`, `48m`, `1h 10m`) without showing empty URL/title/path stubs.
  - When zero sessions have been recorded yet on initial launch, display a calm app-only empty state explaining that TimeFloo is actively recording local app activity with zero permissions required, and offer a direct link to open **Privacy & Sensors** only if the user wants optional detail later.
- **Hourly Timeline & Manual Timer Separation**: Render automatic `AppActivity` blocks along the vertical hourly timeline with a live `Now` marker. Manual `TaskActivity` entries render in a clearly distinguished lane or badge so users can inspect both without overwriting raw automatic spans.
- **Inline Unassigned Apps Triage**: Below the hourly timeline card, display an **Unassigned Apps** card with a count badge and one row per unassigned `Application` (app icon, display name, and total duration, e.g., `Safari (34m)`, `Notes (18m)`):
  - Each row includes an inline **Assign to Project** picker (`NSPopUpButton` / SwiftUI `Picker`) so users assign the app to a `Project` in **two clicks or fewer** without opening a separate modal.
  - Manual inline assignment sets `projectAssignmentSource = "manual"` and `ruleID = null`, protecting the user's choice from accidental retroactive rule overwrites unless explicitly forced.

### 3.2 Tab 2: Rules & Dry-Run Audit

- **Human-Readable JSON Rule Editor**: Edit structured `RuleSpec` predicates (`schema/v1/predicate-ast.schema.json`) per project with priority ordering and optional WCAG-validated project color/icon/pattern pickers.
- **Deterministic Dry-Run Preview Pane**: Before mutating local SQLite rows, users run a **Dry-Run Preview** that displays:
  - Total affected `AppActivity` session count and per-project assignment deltas (including prior `ruleID` transitions).
  - Count of skipped manual overrides (`projectAssignmentSource == "manual"`, including explicit manual unassignment where `projectID` is `null`).
  - **Dead or Shadowed Rule Warnings**: Explicit inline alerts identifying rules that can never match or are shadowed by higher-priority rules.
- **Explicit Apply Gate**: Batch changes are committed to SQLite only after the user reviews the dry-run preview and clicks **Apply**.

### 3.3 Tab 3: Export & Retention

- **Local Exports**: Export filtered or date-scoped activity reports to `CSV`, `JSON`, `Markdown`, and `HTML` (rendered via the single headless WCAG 2.2 AA template builder in `TimeFlooCore`).
- **Retention & Local Policy**: Configure local data-retention pruning windows and manage local drop-at-capture blocklists (`blockedAppIdentifiers`, `blockedDomains` per [`schema/v1/tracking-policy.schema.json`](../schema/v1/tracking-policy.schema.json)).
- **Out-of-Scope Guardrail**: Do not include cloud sync configuration, third-party telemetry toggles, or macOS Biome `SEGB v2` import controls in Phase 1.

## 4. Dedicated Privacy & Optional Sensors Sheet

The **Privacy & Optional Sensors** sheet is opened on demand from the main window's **Privacy & Sensors** toolbar button or the menu bar. It displays a `Local Only` badge in the header and separates each optional sensor into its own independent, reversible opt-in card. Both cards default to **Off** and can be toggled off at any time without restarting the app.

### 4.1 Card 1: Browser Hostnames (AppleEvents Opt-In)

- **Primary Label**: `Browser Hostnames` (do not use `AppleEvents` or `Appscript` as the primary label).
- **Default State**: `Off`.
- **Required Honest Consent Copy** (per [`COMPLIANCE.md`](../COMPLIANCE.md)):
  > Transiently inspects active tab URL in memory and stores hostname only. Full URLs are never saved.
- **Behavior**:
  - Enabling requests per-browser macOS Automation consent only after the user explicitly toggles the switch.
  - Only the normalized lowercase hostname (e.g., `example.com`) is persisted in `AppActivity.domain`; paths, query strings, and fragments are discarded in memory.
  - Disabling immediately stops hostname extraction and keeps core app-level tracking running with zero restart.

### 4.2 Card 2: Window Titles & Paths (`AXUIElement` Opt-In)

- **Primary Label**: `Window Titles & Paths` (do not use `AXUIElement` or `TCC` as the primary label).
- **Default State**: `Off`.
- **Required macOS 27.3 Disclosure Box** (shown *before* any OS permission request, per [`docs/TIMING_REVERSE_ENGINEERING.md`](TIMING_REVERSE_ENGINEERING.md) and [`docs/PLATFORM_FEASIBILITY.md`](PLATFORM_FEASIBILITY.md)):
  - Rendered inside a distinct amber warning callout with a warning icon and an explicit **Review & Enable** confirmation button:
  > macOS 27.3 shows a 5-warning 'System & App Protection Override' sheet, asks for your password, targets TimeFloo Helper, and adds a persistent blue menu-bar indicator.
- **Behavior**:
  - Toggling the switch or clicking **Review & Enable** triggers the macOS permission flow only after this disclosure is visible and acknowledged.
  - Disabling immediately stops reading window titles and document paths (`title` and `path` return to `null`) without restarting TimeFloo.

### 4.3 Graceful Degradation on Denial or Revocation

When a user denies an OS permission prompt or later revokes access in System Settings for either **Browser Hostnames** or **Window Titles & Paths**:

1. **No blocking error modals**: Never interrupt the user with an alert dialog or force a restart.
2. **Automatic fallback to app-level tracking**: Core `AppActivity` capture continues uninterrupted with `domain: null`, `title: null`, and/or `path: null` as appropriate.
3. **Non-blocking status badge**: Display a calm, non-blocking status badge inside the affected sensor card (and a compact indicator in the Today Timeline banner when relevant), e.g., `Permission not granted · App-only mode active`, with an optional inline `Open System Settings` link.
4. **Full core functionality**: Today Timeline, inline Unassigned Apps triage, manual `TaskActivity` timers, Rules & Dry-Run Audit, and Export & Retention remain 100% functional.

## 5. Accessibility Alignment (WCAG 2.2 Level AA)

All surfaces defined in this specification must satisfy [`docs/ACCESSIBILITY_CONTRACT.md`](ACCESSIBILITY_CONTRACT.md):

- **Shared accessible SwiftUI wrappers**: Menu-bar popover items, segmented tabs, timeline blocks, inline project pickers, rule dry-run diff rows, and privacy sheet sensor toggles must use shared accessible SwiftUI wrappers exposing accurate VoiceOver programmatic name, role, and value (`SC 4.1.2` / `G135`).
- **Full keyboard operability & visible focus**: Every interactive control across the popover, 3-tab window, inline unassigned-app pickers, dry-run Apply button, and Privacy & Optional Sensors sheet must be operable via keyboard without traps (`SC 2.1.1`) and render visible focus indicators (`SC 2.4.7`).
- **Non-color cues & contrast**: Project badges and timeline bars pair color with `Project.title`, semantic icon, and fill pattern (`SC 1.4.1`), while meeting `>= 4.5:1` normal text contrast (`SC 1.4.3`) and `>= 3:1` non-text contrast (`SC 1.4.11`) in both light and dark modes.
- **No tracking-permission coupling**: User-facing accessibility uses native SwiftUI/AppKit accessibility APIs and never requires enabling the optional `Window Titles & Paths` (`AXUIElement`) sensor.

## 6. Acceptance Criteria & Verification Gates

Every Phase 1–2 macOS UI PR must verify all of the following before merge:

- [ ] **Zero-TCC first run**: Launching TimeFloo for the first time starts local app tracking with 0 macOS permission dialogs and lands on Today Timeline with clear app-only guidance.
- [ ] **Compact 3-control menu-bar popover**: Popover displays current tracking status, quick `TaskActivity` manual timer, and Pause/Resume without scrolling and without rule editors.
- [ ] **Inline 2-click triage**: Users can assign an unassigned `Application` to a `Project` directly on Today Timeline in two clicks or fewer without a separate modal, and without overwriting automatic vs. manual record boundaries.
- [ ] **Safe rule dry-run audit**: Users can run a rule dry-run preview in **Rules & Dry-Run Audit** and inspect affected session counts, preserved manual overrides, and dead/shadowed-rule warnings before clicking **Apply**.
- [ ] **Honest, reversible opt-in disclosures**: Both optional sensor cards in **Privacy & Optional Sensors** default to **Off**, use plain user language (no `AXUIElement`/`NSWorkspace` in primary labels), display the transient-memory-read statement (Browser Hostnames) and macOS 27.3 5-warning "System & App Protection Override" disclosure (Window Titles & Paths) prior to any OS prompt, and remain reversible without restarting the app.
- [ ] **Graceful degradation**: Denying or revoking either optional sensor shows a non-blocking status badge instead of an error modal and leaves Today Timeline and manual timers fully functional.
- [ ] **WCAG 2.2 AA compliance**: Keyboard walkthrough, visible focus, VoiceOver name/role/value, and light/dark contrast pass per [`docs/ACCESSIBILITY_CONTRACT.md`](ACCESSIBILITY_CONTRACT.md).
