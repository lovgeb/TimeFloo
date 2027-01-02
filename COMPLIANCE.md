# Compliance, Clean-Room & Trademark Policy

TimeFloo is an independent, open-source, privacy-first time-tracking project licensed under the [MIT License](LICENSE).

## 1. Non-Affiliation & Trademark Disclaimer

- TimeFloo is **not affiliated with, endorsed by, sponsored by, or derived from** Timing Software GmbH, Setapp Limited, Apple Inc., or Huawei Technologies Co., Ltd.
- **Timing** and **Timing.app** are trademarks of Timing Software GmbH. **Setapp** is a trademark of Setapp Limited. **macOS**, **iOS**, **iPadOS**, **Safari**, **Shortcuts**, **iCloud**, and **AppKit/SwiftUI** are trademarks of Apple Inc. **HarmonyOS** and **ArkTS/ArkUI** are trademarks of Huawei Technologies Co., Ltd.
- All product names are used solely for factual comparison, interoperability planning, and architectural context (nominative fair use).

## 2. Clean-Room Research & Interoperability Boundaries

- Documentation in [`docs/TIMING_REVERSE_ENGINEERING.md`](docs/TIMING_REVERSE_ENGINEERING.md) records high-level, read-only interoperability and product-architecture observations (process layout, public entitlements, OS API usage patterns, and conceptual schema design).
- **Zero proprietary code or assets**: TimeFloo does not contain, copy, translate, or redistribute proprietary source code, binaries, icons, UI assets, bundled documentation, full `.sdef` scripting dictionaries, full `Info.plist` dumps, or raw symbol dumps from Timing.app or any other commercial software.
- **No DRM, licensing, or access-control circumvention**: TimeFloo strictly prohibits any research, code, or documentation related to bypassing Setapp licensing, software activation, DRM, code signing, or operating-system TCC/privacy controls.

## 3. Privacy-First Commitments

- **Local-first by default**: All collected activity records live in a local SQLite database (`WAL` mode) controlled by the user.
- **Minimal data collection**: Full URLs, query parameters, window titles, and document paths are **off by default**. Core tracking must never require Full Disk Access (`knowledgeC.db`, `Biome`, `History.db`) or default-on Accessibility (`AXUIElement`) permissions.
- **Honest consent copy**: If an opt-in feature transiently inspects data in memory (such as extracting a browser hostname via AppleEvents), documentation and UI copy must state that fact honestly (see [`docs/MACOS_UI_SHELL_SPEC.md`](docs/MACOS_UI_SHELL_SPEC.md) for the normative `Privacy & Optional Sensors` sheet disclosures).
- **No unencrypted cloud sync or third-party AI telemetry**: TimeFloo's core product does not send user activity data to remote servers or third-party cloud LLM APIs.

## 4. Public Repository Hygiene

Before committing or pushing any change to `lovgeb/TimeFloo`, contributors and automated agents must ensure the diff contains **none** of the following:

- Personal absolute filesystem paths (e.g. local home directory paths), usernames, hostnames, or personal email addresses.
- Secrets, API keys, tokens, credentials, certificates, provisioning profiles, or `.env` files.
- Local SQLite databases (`*.sqlite*`, `*.db*`), exported user activity logs, or screenshots containing private data.
- Verbatim copyrighted documentation, source dumps, full `.sdef`/`plist` dumps, or proprietary assets.
- References to unrelated private repositories, internal projects, or machine-specific tooling paths.
