# TimeFloo

Privacy-first, local-first screen & activity time tracker — starting with **macOS**, designed from day one to extend cleanly to **iOS** and **HarmonyOS** via an open JSON schema contract.

> **Status**: Planning & architecture phase. Schema v1 contracts are published; no application code yet.

## Why TimeFloo?

- **Local-first & zero telemetry**: Activity records stay in a local SQLite (`WAL` mode) database with no mandatory cloud account, no non-E2EE sync, and no third-party crash/analytics SDKs.
- **Zero required sensitive permissions**: Core macOS tracking is event-driven (`NSWorkspace` notifications) and requires **no Full Disk Access** and **no default-on Accessibility** permission.
- **Transparent & automatable**: Human-readable JSON rules with dry-run auditing, plus planned ungated local CLI and read-only MCP access (`127.0.0.1`) with full filter and export parity.
- **Cross-platform by contract**: Separates core domain models and [`schema/v1/`](schema/v1/) ingestion envelopes from platform-specific collectors and importers.

## Documentation & Contracts

- [`PLAN.md`](PLAN.md) — Product positioning, **"How TimeFloo Surpasses Timing"** matrix, architecture diagram, and execution-ready milestone roadmap.
- [`schema/v1/`](schema/v1/) — JSON Schema (Draft 2020-12) contracts for [`activity-session.schema.json`](schema/v1/activity-session.schema.json), [`predicate-ast.schema.json`](schema/v1/predicate-ast.schema.json), [`daily-summary.schema.json`](schema/v1/daily-summary.schema.json), [`import-batch.schema.json`](schema/v1/import-batch.schema.json), and [`tracking-policy.schema.json`](schema/v1/tracking-policy.schema.json).
- [`docs/TIMING_REVERSE_ENGINEERING.md`](docs/TIMING_REVERSE_ENGINEERING.md) — Clean-room, read-only architectural and interoperability research notes on Timing.app.
- [`docs/TIMING_UX_GAPS.md`](docs/TIMING_UX_GAPS.md) — Competitive gaps analysis and anti-patterns TimeFloo avoids.
- [`docs/PLATFORM_FEASIBILITY.md`](docs/PLATFORM_FEASIBILITY.md) — API, permission, and privacy feasibility matrix across **macOS**, **iOS**, and **HarmonyOS**.
- [`docs/ACCESSIBILITY_CONTRACT.md`](docs/ACCESSIBILITY_CONTRACT.md) — Shared WCAG 2.2 Level AA accessibility contract for exported HTML reports and native UI components.
- [`docs/MACOS_UI_SHELL_SPEC.md`](docs/MACOS_UI_SHELL_SPEC.md) — Split-surface macOS UI shell specification (`LSUIElement` menu-bar popover, 3-tab main window, app-only empty states, inline triage, and Privacy & Optional Sensors sheet with macOS 27.3 disclosures).
- [`COMPLIANCE.md`](COMPLIANCE.md) — Independence statement, trademark disclaimers, clean-room boundaries, and public-repo hygiene rules.
- [`AGENTS.md`](AGENTS.md) — Contributor and automated-agent conventions.

## Schema Validation & Local CI Checks

Install the Python validator dependency once (`python3 -m pip install "jsonschema>=4.23,<5"`), then run the same offline schema, cross-file `$ref`, and fixture harness executed by [`.github/workflows/ci.yml`](.github/workflows/ci.yml):

```bash
python3 scripts/validate_schemas.py
```

Once Phase 1 introduces `Package.swift`, run the matching Swift build and test checks locally on macOS:

```bash
swift build -j 4
swift test -j 4
```

## Independence & Trademark Disclaimer

TimeFloo is an independent open-source project licensed under the [MIT License](LICENSE). It is **not affiliated with, endorsed by, or derived from** Timing Software GmbH, Setapp Limited, Apple Inc., or Huawei Technologies Co., Ltd. See [`COMPLIANCE.md`](COMPLIANCE.md) for full clean-room and trademark details.
