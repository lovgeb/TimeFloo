# AGENTS.md — Contributor & Agent Guidelines

This repository (`lovgeb/TimeFloo`) is a **public, open-source** project. All human contributors and automated agents (including Stitch Loop agents) must follow these rules.

## 1. Non-Negotiable Architecture & Privacy Rules

- **No Full Disk Access (FDA)**: Core tracking must never read `knowledgeC.db`, `Biome`, `RMAdminStore-*.sqlite`, or browser `History.db`.
- **No default-on Accessibility (`AXUIElement`)**: Window-title and document-path extraction must remain strictly optional and off by default (excluded from onboarding).
- **Local-first & minimal fields**: Store only what is needed in local SQLite (`WAL` mode). Keep `domain`, `title`, and `path` nullable; never persist full URLs or query strings in default mode.
- **No mandatory cloud / non-E2EE sync / cloud LLM telemetry**: Exports and optional local integrations (e.g., read-only MCP) stay on `127.0.0.1` or user-controlled files/folders.
- **Event-driven over polling**: Prefer `NSWorkspace.didActivateApplicationNotification` and sleep/wake/lock notifications over tight polling timers.

## 2. Public-Repo Compliance Rules

- Read [`COMPLIANCE.md`](COMPLIANCE.md) before adding research notes, parsers, or third-party references.
- **Never commit**:
  - Personal absolute paths, usernames, hostnames, or emails.
  - Secrets, tokens, API keys, signing certificates, or `.env` files.
  - Databases (`*.sqlite*`, `*.db*`), personal activity exports, or private screenshots.
  - Copyrighted verbatim docs, full `.sdef`/plist dumps, raw symbol dumps, or proprietary assets.
  - DRM, license, or Setapp bypass code or instructions.
  - References to unrelated private projects or internal repositories.
- **Local & CI pre-commit verification**: Install and run the repository's `pre-commit` hook suite (JSON/YAML/Markdown linting, secret scanning via `gitleaks`, and `scripts/check-compliance.sh`) locally before opening a pull request so local checks match `.github/workflows/pre-commit.yml`:

  ```bash
  pre-commit install
  pre-commit run --all-files --show-diff-on-failure
  ```

## 3. Code, Schema & PR Conventions

- **Keep changes small, focused, and verifiable**: Prefer minimal diffs tied to one phase/milestone in [`PLAN.md`](PLAN.md).
- **Pull request workflow**: All changes to `main` must enter through a pull request from a feature branch (see [`CONTRIBUTING.md`](CONTRIBUTING.md)). Review ownership is defined in [`.github/CODEOWNERS`](.github/CODEOWNERS) and enforced with at least one approving review and conversation resolution via [`.github/rulesets/main.json`](.github/rulesets/main.json).
- **Schema first**: Cross-platform data contracts live in `schema/v1/` with valid/invalid fixtures under `schema/v1/fixtures/`. Any change to normalized entities (`Device`, `Application`, `AppActivity`, `TaskActivity`, `Project`, `Filter`, `ImportBatch`) must pass `python3 scripts/validate_schemas.py` (the same JSON syntax, Draft 2020-12 meta-schema, local `$ref`, and fixture check run in `.github/workflows/ci.yml`) and document breaking changes.
- **Local verification**: Before opening or updating a pull request, run `python3 scripts/validate_schemas.py`, validate the ruleset JSON (`python3 -m json.tool .github/rulesets/main.json > /dev/null`), and check the apply script (`bash -n scripts/apply-branch-ruleset.sh && ./scripts/apply-branch-ruleset.sh --dry-run`).
- **Swift discipline**: Keep `TimeFlooCore` pure and platform-agnostic (no `AppKit`/`SwiftUI` imports in core domain/storage/rule logic). Add unit tests for rule matching, idle coalescing, and idempotent `ImportBatch` deduplication. Once `Package.swift` exists, verify changes locally with `swift build -j 4` and `swift test -j 4` to match the CI `swift-build-and-test` job.
- **Fact vs. assumption**: Clearly label observed API/OS behavior versus inferred or planned behavior in docs and PR descriptions.
- **macOS UI shell & privacy consent**: Every PR implementing or modifying macOS UI surfaces must follow [`docs/MACOS_UI_SHELL_SPEC.md`](docs/MACOS_UI_SHELL_SPEC.md) (compact 3-control menu-bar popover, 3-tab main window, zero-permission first-run empty state, inline unassigned-app triage, dry-run rule audit preview, and dedicated `Privacy & Optional Sensors` sheet with plain-language macOS 27.3 disclosures and non-blocking graceful degradation).

### User-Facing Accessibility

- **WCAG 2.2 Level AA contract**: Every PR that adds or modifies exported HTML reports or native UI surfaces (macOS SwiftUI/AppKit, iOS SwiftUI, HarmonyOS ArkUI) must comply with [`docs/ACCESSIBILITY_CONTRACT.md`](docs/ACCESSIBILITY_CONTRACT.md) and the corresponding milestone *Verify* clause in [`PLAN.md`](PLAN.md).
- **Distinct from macOS `AXUIElement` tracking**: User-facing accessibility relies solely on standard HTML semantics and native platform UI accessibility APIs (SwiftUI / ArkUI) so TimeFloo's own outputs and UI work with keyboard navigation and screen readers. It **never** weakens Section 1's prohibition on default-on macOS `AXUIElement` TCC tracking permissions.
- **Reuse shared accessible components**: Render all CLI and local MCP HTML reports through one headless HTML report template builder in pure-Swift `TimeFlooCore` (tested in `TimeFlooCoreTests`), and build native UI screens with shared accessible SwiftUI/ArkUI wrappers rather than ad-hoc per-view overrides.

## 4. Git Safety Rules

- Never push directly to `main`, force push, rewrite shared history, push tags, or delete remote branches without explicit maintainer approval.
- Server-side protection for `main` (blocking deletion, force pushes, and unreviewed merges) is codified in [`.github/rulesets/main.json`](.github/rulesets/main.json) and synced by a repository administrator via `./scripts/apply-branch-ruleset.sh`. Do not add `required_status_checks` entries for workflows that do not exist yet (see [`CONTRIBUTING.md`](CONTRIBUTING.md)).
- Keep build artifacts (`.build/`, `DerivedData/`, `.swiftpm/`, `dist/`), local agent symlinks (`.agents/`), and databases out of git.
