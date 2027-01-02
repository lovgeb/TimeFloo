# TimeFloo Accessibility Contract (WCAG 2.2 Level AA)

> Shared, reusable accessibility specification for all TimeFloo exported HTML reports and native UI surfaces across **macOS** (SwiftUI/AppKit), **iOS** (SwiftUI), and **HarmonyOS** (ArkTS/ArkUI).

## 1. Scope & Privacy Boundary

- **Target standard**: **W3C WCAG 2.2 Level AA** applies to every user-facing HTML export (CLI and local MCP) and every native UI milestone in [`PLAN.md`](../PLAN.md) (Phase 1 through Phase 4).
- **Clear separation from macOS `AXUIElement` tracking permission**:
  - User-facing accessibility means making TimeFloo's **own** exported HTML reports and native UI controls operable by keyboard users, screen readers (VoiceOver, NVDA, TalkBack, HarmonyOS screen reader), and low-vision users using standard HTML semantics and platform UI accessibility APIs.
  - This **never** requires enabling macOS's `AXUIElement` TCC permission (*"System & App Protection Override"* on macOS 27.3) to read other applications' windows. All privacy and permission invariants in [`AGENTS.md`](../AGENTS.md) remain strictly enforced.
- **Pure-Swift core invariant**: `TimeFlooCore` remains pure, platform-agnostic Swift with **zero `AppKit` or `SwiftUI` imports**. HTML report generation stays headless in `TimeFlooCore` and is verified directly in `TimeFlooCoreTests`.

## 2. Normative WCAG 2.2 Criteria & Verified Techniques

Every exported HTML report and native UI surface must satisfy the following W3C WCAG 2.2 criteria and techniques:

| Criterion | Level | Applies To | Normative Requirement & Verified Techniques |
|---|---|---|---|
| **[SC 1.3.1 Info and Relationships](https://www.w3.org/TR/WCAG22/#info-and-relationships)** | A | HTML reports, native UI | Convey document structure, landmarks, headings, and tabular relationships programmatically rather than through visual styling alone. Use semantic HTML elements ([H101](https://www.w3.org/WAI/WCAG22/Techniques/html/H101), [G115](https://www.w3.org/WAI/WCAG22/Techniques/general/G115)) and landmark regions (`<header>`, `<nav>`, `<main>`, `<footer>`, [ARIA11](https://www.w3.org/WAI/WCAG22/Techniques/aria/ARIA11)); data tables must use `<caption>`, `<thead>`/`<tbody>`, and `<th scope="col">` / `<th scope="row">`. |
| **[SC 1.4.3 Contrast (Minimum)](https://www.w3.org/TR/WCAG22/#contrast-minimum)** | AA | HTML reports, native UI (light & dark themes) | Maintain at least **4.5:1** contrast ratio for normal text and **3:1** for large text (>=18 pt / 24 px regular, or >=14 pt / 18.66 px bold) per [G18](https://www.w3.org/WAI/WCAG22/Techniques/general/G18). Avoid low-contrast muted palettes in both light and dark modes. |
| **[SC 1.4.11 Non-text Contrast](https://www.w3.org/TR/WCAG22/#non-text-contrast)** | AA | HTML reports, native UI | Maintain at least **3:1** contrast against adjacent colors for meaningful graphical objects (timeline/summary chart bars, status indicators) and UI control boundaries (buttons, inputs, focus rings). |
| **[SC 2.1.1 Keyboard](https://www.w3.org/TR/WCAG22/#keyboard)** | A | HTML reports, native UI | All interactive functionality (starting/stopping timers, navigating timelines, inspecting rule dry-run diffs, expanding/filtering report sections, dismissing away-return prompts) must be fully operable via keyboard without a mouse and without keyboard traps ([G202](https://www.w3.org/WAI/WCAG22/Techniques/general/G202)). |
| **[SC 2.4.2 Page Titled](https://www.w3.org/TR/WCAG22/#page-titled)** | A | HTML reports | Every exported HTML document must include a non-empty, descriptive `<title>` identifying the report type and date range or scope (e.g., `TimeFloo Activity Report — 2027-01-01`) per [G88](https://www.w3.org/WAI/WCAG22/Techniques/general/G88). |
| **[SC 2.4.7 Focus Visible](https://www.w3.org/TR/WCAG22/#focus-visible)** | AA | HTML reports, native UI | Every keyboard-focusable element must render a clearly visible focus indicator. Preserve or enhance native browser/OS focus rings (`:focus-visible`, never `outline: none` without a high-contrast replacement) per [G149](https://www.w3.org/WAI/WCAG22/Techniques/general/G149). |
| **[SC 3.1.1 Language of Page](https://www.w3.org/TR/WCAG22/#language-of-page)** | A | HTML reports | The root `<html>` element of every exported HTML report must declare a valid BCP 47 `lang` attribute (e.g., `<html lang="en">`) per [H57](https://www.w3.org/WAI/WCAG22/Techniques/html/H57). |
| **[SC 4.1.2 Name, Role, Value](https://www.w3.org/TR/WCAG22/#name-role-value)** | A | HTML reports, native UI | Every interactive control must expose an accurate programmatic name, role, and state/value to assistive technologies. For HTML controls, use native markup first ([G108](https://www.w3.org/WAI/WCAG22/Techniques/general/G108)) and `aria-label` ([ARIA14](https://www.w3.org/WAI/WCAG22/Techniques/aria/ARIA14)) or `aria-labelledby` ([ARIA16](https://www.w3.org/WAI/WCAG22/Techniques/aria/ARIA16)) only where visible text alone is insufficient. For native SwiftUI and ArkUI views, expose semantics through platform accessibility APIs ([G135](https://www.w3.org/WAI/WCAG22/Techniques/general/G135)). |

## 3. Reusable Component Architecture (No Ad-Hoc Per-View Overrides)

Future implementation PRs must centralize accessibility guarantees in shared base components instead of scattering ad-hoc per-view or per-export overrides:

### 3.1 Single HTML Report Template Builder (`TimeFlooCore`)
- **Single source of truth**: Both the Phase 1.7 CLI and the Phase 2 local MCP server must render HTML exports through **one shared HTML report template builder** in `TimeFlooCore`.
- **Self-contained & offline-first**: Exported HTML files must be self-contained static documents with embedded minimal CSS and **zero external CSS frameworks or JavaScript bundles**, so reports open offline across Safari, Chrome, and Firefox with native focus rings ([G149](https://www.w3.org/WAI/WCAG22/Techniques/general/G149)).
- **Graceful degradation**: Any optional interactive sorting or filtering must degrade gracefully to plain, semantic HTML tables (`<table>`, `<caption>`, `<thead>`, `<th scope="col|row">`, `<tbody>`) when JavaScript is disabled or unavailable.
- **Required template structure**:
  - `<!DOCTYPE html>` and `<html lang="...">` ([H57](https://www.w3.org/WAI/WCAG22/Techniques/html/H57)).
  - Descriptive `<title>` ([G88](https://www.w3.org/WAI/WCAG22/Techniques/general/G88)).
  - Semantic landmarks (`<header>`, `<main>`, `<footer>`, and `<nav>` when section navigation is present) with ordered headings (`<h1>` -> `<h2>` -> `<h3>`) ([H101](https://www.w3.org/WAI/WCAG22/Techniques/html/H101), [G115](https://www.w3.org/WAI/WCAG22/Techniques/general/G115), [ARIA11](https://www.w3.org/WAI/WCAG22/Techniques/aria/ARIA11)).
  - Pre-validated light and dark CSS color tokens meeting SC 1.4.3 (>=4.5:1 normal text, >=3:1 large text) and SC 1.4.11 (>=3:1 chart bars and control borders).
  - Native `<button>`, `<a>`, `<input>`, and `<select>` controls ([G108](https://www.w3.org/WAI/WCAG22/Techniques/general/G108)) with `aria-label` ([ARIA14](https://www.w3.org/WAI/WCAG22/Techniques/aria/ARIA14)) or `aria-labelledby` ([ARIA16](https://www.w3.org/WAI/WCAG22/Techniques/aria/ARIA16)) for icon-only or ambiguous controls.

### 3.2 Shared Accessible Wrappers in Native UIs (SwiftUI & ArkUI)
- **macOS & iOS (SwiftUI)**: Define shared accessible wrapper components (e.g., timeline rows, timer action buttons, summary metric cards, rule dry-run diff rows, and away-return prompt actions) that enforce platform accessibility APIs ([G135](https://www.w3.org/WAI/WCAG22/Techniques/general/G135)): `.accessibilityLabel(...)`, `.accessibilityValue(...)`, `.accessibilityAddTraits(...)`, keyboard shortcuts/focusable containers, and semantic color tokens meeting SC 1.4.3 / SC 1.4.11.
- **HarmonyOS (ArkUI / ArkTS)**: Define shared accessible ArkUI wrappers using standard HarmonyOS accessibility properties (`accessibilityText`, `accessibilityDescription`, `accessibilityLevel`, `focusable(true)`, and visible focus styling) per [G135](https://www.w3.org/WAI/WCAG22/Techniques/general/G135), rather than duplicating ad-hoc attributes across individual screens.
- **Native controls first**: Prefer standard SwiftUI/AppKit and ArkUI controls over custom canvas/gesture-only widgets so VoiceOver and platform screen readers receive consistent roles, traits, and keyboard navigation automatically.

## 4. Pull Request Verification Gates

Every PR touching HTML exports or native UI surfaces must satisfy both the automated checks and the manual verification checklist below before merge.

### 4.1 Automated Checks (CI / Unit Tests)
- **HTML Exports (`TimeFlooCoreTests`)**:
  - Assert root `<html lang="...">` is present and valid ([SC 3.1.1](https://www.w3.org/TR/WCAG22/#language-of-page) / [H57](https://www.w3.org/WAI/WCAG22/Techniques/html/H57)).
  - Assert non-empty, descriptive `<title>` matches report metadata ([SC 2.4.2](https://www.w3.org/TR/WCAG22/#page-titled) / [G88](https://www.w3.org/WAI/WCAG22/Techniques/general/G88)).
  - Assert required landmarks (`<header>`, `<main>`, `<footer>`), single `<h1>` with non-skipped heading hierarchy, and data tables with `<caption>` and `<th scope="...">` ([SC 1.3.1](https://www.w3.org/TR/WCAG22/#info-and-relationships) / [H101](https://www.w3.org/WAI/WCAG22/Techniques/html/H101), [G115](https://www.w3.org/WAI/WCAG22/Techniques/general/G115), [ARIA11](https://www.w3.org/WAI/WCAG22/Techniques/aria/ARIA11)).
  - Assert no interactive `<div>`/`<span>` click handlers without native control semantics, and verify every icon-only or ambiguous control has an accessible name ([SC 4.1.2](https://www.w3.org/TR/WCAG22/#name-role-value) / [G108](https://www.w3.org/WAI/WCAG22/Techniques/general/G108), [ARIA14](https://www.w3.org/WAI/WCAG22/Techniques/aria/ARIA14), [ARIA16](https://www.w3.org/WAI/WCAG22/Techniques/aria/ARIA16)).
  - Assert embedded CSS does not strip focus outlines without a visible replacement ([SC 2.4.7](https://www.w3.org/TR/WCAG22/#focus-visible) / [G149](https://www.w3.org/WAI/WCAG22/Techniques/general/G149)) and validate light/dark palette tokens meet >=4.5:1 text contrast ([SC 1.4.3](https://www.w3.org/TR/WCAG22/#contrast-minimum) / [G18](https://www.w3.org/WAI/WCAG22/Techniques/general/G18)) and >=3:1 non-text contrast ([SC 1.4.11](https://www.w3.org/TR/WCAG22/#non-text-contrast)).
  - Assert CLI and local MCP HTML exports invoke the same `TimeFlooCore` template builder and produce structurally consistent accessible markup.
- **Native UIs (SwiftUI / ArkUI)**:
  - Unit/UI tests verify shared accessible wrappers expose non-empty programmatic labels, roles/traits, and dynamic values/states ([SC 4.1.2](https://www.w3.org/TR/WCAG22/#name-role-value) / [G135](https://www.w3.org/WAI/WCAG22/Techniques/general/G135)).
  - Verify contrast ratios for shared light/dark color tokens meet SC 1.4.3 and SC 1.4.11.

### 4.2 Manual Verification Checklist (Pre-Merge)
- [ ] **Keyboard-only walkthrough ([SC 2.1.1](https://www.w3.org/TR/WCAG22/#keyboard) / [G202](https://www.w3.org/WAI/WCAG22/Techniques/general/G202))**: Navigate the entire workflow (or exported HTML report) using only `Tab`, `Shift+Tab`, `Enter`, `Space`, `Escape`, and arrow keys with zero keyboard traps.
- [ ] **Focus visibility ([SC 2.4.7](https://www.w3.org/TR/WCAG22/#focus-visible) / [G149](https://www.w3.org/WAI/WCAG22/Techniques/general/G149))**: Confirm every focused control displays a clear, high-contrast focus ring in both light and dark modes.
- [ ] **Screen-reader spot check ([SC 1.3.1](https://www.w3.org/TR/WCAG22/#info-and-relationships), [SC 4.1.2](https://www.w3.org/TR/WCAG22/#name-role-value))**: Verify with VoiceOver (macOS/iOS) or the platform screen reader (HarmonyOS / browser screen reader for HTML) that landmarks, headings, table headers, and interactive controls announce accurate names, roles, and states.
- [ ] **Contrast & offline check ([SC 1.4.3](https://www.w3.org/TR/WCAG22/#contrast-minimum), [SC 1.4.11](https://www.w3.org/TR/WCAG22/#non-text-contrast))**: Verify light and dark mode readability for text, chart bars, and control borders; for HTML exports, confirm the file opens offline with no external network requests.
- [ ] **Privacy & TCC check**: Confirm zero macOS `AXUIElement` permission prompts are triggered by user-facing accessibility features.
