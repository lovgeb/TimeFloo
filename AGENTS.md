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

## 3. Code, Schema & PR Conventions

- **Keep changes small, focused, and verifiable**: Prefer minimal diffs tied to one phase/milestone in [`PLAN.md`](PLAN.md).
- **Schema first**: Cross-platform data contracts live in `schema/v1/` with valid/invalid fixtures under `schema/v1/fixtures/`. Any change to normalized entities (`Device`, `Application`, `AppActivity`, `TaskActivity`, `Project`, `Filter`, `ImportBatch`) must pass `python3 scripts/validate_schemas.py` (the same JSON syntax, Draft 2020-12 meta-schema, local `$ref`, and fixture check run in `.github/workflows/ci.yml`) and document breaking changes.
- **Swift discipline**: Keep `TimeFlooCore` pure and platform-agnostic (no `AppKit`/`SwiftUI` imports in core domain/storage/rule logic). Add unit tests for rule matching, idle coalescing, and idempotent `ImportBatch` deduplication. Once `Package.swift` exists, verify changes locally with `swift build -j 4` and `swift test -j 4` to match the CI `swift-build-and-test` job.
- **Fact vs. assumption**: Clearly label observed API/OS behavior versus inferred or planned behavior in docs and PR descriptions.

## 4. Git Safety Rules

- Never force push, rewrite shared history, push tags, or delete remote branches without explicit maintainer approval.
- Keep build artifacts (`.build/`, `DerivedData/`, `.swiftpm/`, `dist/`), local agent symlinks (`.agents/`), and databases out of git.
