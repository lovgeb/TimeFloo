# Screen Time & Usage-Tracking Feasibility: macOS, iOS, and HarmonyOS

> Verified host environment (2027-01-01): `macOS 27.4 (26D5036l)`, `Xcode 27.3 (27C47)`, `MacOSX27.3.sdk`, `iPhoneOS27.3.sdk`. HarmonyOS findings are based on public Huawei developer docs (2027-01-02) and must be verified on a real HarmonyOS NEXT device/SDK during Phase 4.

## 1. Executive Summary

All three major platforms enforce strong privacy boundaries that prevent standard third-party consumer apps from freely reading system-wide usage of *other* apps:

- **macOS (Direct Release / Non-Sandboxed Hardened Runtime)**: Full real-time **self-collected** tracking works cleanly without Full Disk Access (`NSWorkspace`, `CGEventSource`, `IOPMCopyAssertionsByProcess`, opt-in AppleEvents browser hostnames). Reading Apple's own Screen Time history requires brittle private databases (`knowledgeC.db` / Biome `SEGB v2`).
- **iOS**: Public `DeviceActivity` / `FamilyControls` APIs cannot export raw app durations/domains to your own charts/database outside the EU DMA (`FamilyActivityData` in iOS 26.4 SDK). Pragmatic path: user-controlled **Shortcuts JSON export** or **on-device Vision OCR** of Screen Time screenshots.
- **HarmonyOS NEXT**: `@ohos.resourceschedule.usageStatistics` (`@kit.BackgroundTasksKit`) exists for querying foreground/background events and durations, **but querying other apps requires `ohos.permission.BUNDLE_ACTIVE_INFO`**, which is a `system_basic` / `system_grant` privileged permission restricted to system/enterprise/whitelisted apps rather than open AppGallery consumer apps. Plan fallback ingestion (manual timers, screenshot OCR, cross-device sync) alongside checking eligibility.

## 2. macOS Data Sources (SDK 27.3 Verified)

- **TCC probe on a standard macOS test environment (0-byte open / `listdir` only, zero user rows read)**:
  - `~/Library/Application Support/Knowledge/knowledgeC.db` — exists, `PermissionError errno=1 Operation not permitted`
  - `~/Library/Biome/streams` — exists, `PermissionError errno=1 Operation not permitted`
  - `~/Library/Safari/History.db` — exists, `PermissionError errno=1 Operation not permitted`
  - `~/Library/Application Support/com.apple.ScreenTimeAgent` — not present (`errno=2`)
- **Public Apple Frameworks**:
  - `ScreenTime.framework`: `STScreenTimeConfiguration` returns only `enforcesChildRestrictions` (`Bool`). `STWebHistory.fetchHistory`/`fetchAllHistory` (macOS 15.4+ / iOS 18.4+) returns URLs **scoped strictly to the app's own `bundleIdentifier`**.
  - `FamilyControls`, `DeviceActivity`, `ManagedSettings`: **All core APIs are `@available(macOS, unavailable)` even in `MacOSX27.3.sdk`** (only `DeviceActivityAuthorization` `macOS 14.0+` and `FamilyControlsError` exist natively).
  - Standard public APIs that DO work cleanly (non-sandboxed Hardened Runtime): `NSWorkspace`, `CGEventSource`, `IOPMCopyAssertionsByProcess`, `CGWindowListCopyWindowInfo` (window bounds always; `kCGWindowName` requires Screen Recording TCC), `EventKit` (Calendar TCC), `CoreAudio`/`CoreMediaIO`, `INFocusStatusCenter` (`isFocused` bool only, macOS 12+), `SetFocusFilterIntent`.
  - `AXUIElement`: works with Accessibility TCC, **but macOS 27.3 renamed Accessibility to "System & App Protection Override"** (high-friction 5-warning review sheet, password prompt, persistent blue menu-bar indicator). Keep strictly optional & off by default.
- **Private Databases (High Risk — Avoid as Core Dependency)**:
  - `knowledgeC.db` (CoreDuet SQLite): undocumented schema, requires FDA, migrating off to Biome on macOS 15→26→27+.
  - `~/Library/Biome/streams/` (`SEGB v2` + protobuf): confirmed in use by Timing 2027.1 (with targeted folder grant or FDA), undocumented binary format, high breakage risk across OS releases.
  - `RMAdminStore-*.sqlite` (`ScreenTimeAgent`): increasingly restricted even with FDA on macOS 26+.
  - Safari / Chromium `History.db`: stores full URLs, query params, and titles — breaks privacy-first design.

## 3. iOS / iPadOS Data Sources (`iPhoneOS27.3.sdk` Verified)

- **Direct sandbox access**: `knowledgeC.db` and `Biome` are strictly forbidden to third-party iOS apps.
- **`DeviceActivity` / `FamilyControls`**:
  - `ApplicationToken`, `WebDomainToken`, `ActivityCategoryToken` are opaque (`Codable`/`Equatable`/`Hashable` only — no raw bundle ID, name, or domain string).
  - `DeviceActivityReportExtension` runs in an isolated view sandbox: no network, no App Group writes, no IPC to export raw numbers into TimeFloo's database.
  - `com.apple.developer.family-controls` requires per-Bundle-ID Apple approval (App Store / TestFlight, not arbitrary direct distribution).
- **iOS 26.4 SDK `FamilyActivityData` (Not viable globally)**:
  - `@available(macOS, unavailable)` and `@available(macCatalyst, unavailable)`.
  - Requires `com.apple.developer.family-controls.app-and-website-usage`, restricted to **one** exclusive app per device and **EU Apple Accounts (DMA)** in production.
- **Cross-device Screen Time sync on macOS**: Historically read via `knowledgeC.db` `ZSOURCE`/`ZSYNCPEER`, now increasingly unreliable on macOS 15+/26+ (lag, missing remote rows, background refresh inflation, no idle deduction, no mobile Safari URLs).
- **Recommended pragmatic iOS paths**:
  1. **iOS Shortcuts automation** (zero private API): export daily JSON to iCloud Drive / user-selected folder (note: stock *"Get App & Website Activity"* action still needs verification on a real iOS device).
  2. **On-device Vision OCR** (`VNRecognizeTextRequest`): user drops Screen Time screenshots → local parser extracts daily app/category totals → idempotent `ImportBatch`.
  3. **Optional iOS Companion App**: manual timers, project tagging, sync, plus optional display-only `DeviceActivityReport` tab.

## 4. HarmonyOS NEXT Data Sources (Public Docs — Verify on Device in Phase 4)

- **API Module**: `@ohos.resourceschedule.usageStatistics` (also exposed via `@kit.BackgroundTasksKit`; successor to earlier `@ohos.bundleState`).
  - Core methods: `queryBundleEvents(beginTime, endTime, ...)` (foreground/background focus transitions), `queryBundleStateInfos(begin, end, ...)` (cumulative foreground durations), `isIdleState(bundleName, ...)`.
  - Note: Do **not** confuse with `@ohos.file.storageStatistics` (`BundleStats`), which measures disk/cache storage rather than screen time.
- **Critical Permission Gate**:
  - Querying *other* apps' usage requires **`ohos.permission.BUNDLE_ACTIVE_INFO`** (`system_basic` / `system_grant`), restricted to system, privileged, enterprise, or specially approved applications — **not** freely granted to standard public AppGallery consumer apps.
  - System persistence behavior: usage stats are flushed periodically (documented around 30-minute intervals / clock changes / day boundaries), so real-time freshness has lag.
- **Recommended pragmatic HarmonyOS paths**:
  1. Verify eligibility for `BUNDLE_ACTIVE_INFO` early in Phase 4 (depending on whether TimeFloo targets personal/enterprise sideload vs public AppGallery).
  2. Regardless of permission outcome, support **manual timers**, **project categorization**, **HarmonyOS Screen Time screenshot local OCR import**, and **open cross-device sync** (WebDAV / LAN / encrypted file export) targeting TimeFloo's `schema/v1/`.

## 5. Cross-Platform Comparison Matrix

| Platform / Source | Raw Durations & App IDs? | Permission / Gate | Public Store OK? | Stability Risk | Recommended Role in TimeFloo |
|---|---|---|---|---|---|
| **macOS**: `NSWorkspace` + `CGEventSource` + opt-in AppleEvents hostnames | Yes (live, exact) | None (AE opt-in) | Direct HR best (AE hard on MAS) | Low | **Primary Collector (Phase 1)** |
| **macOS**: `AXUIElement` titles/paths | Yes | AX (*"System & App Protection Override"* on 27.3) | Hard | Low | **Optional / Off-by-default** |
| **macOS**: `DeviceActivity` / `FamilyControls` | **No** (unavailable natively) | N/A | N/A | N/A | **No-Go** |
| **macOS**: `knowledgeC.db` / Biome `SEGB v2` | Partial / noisy | FDA or folder grant | No | **Very High** | **Experimental only (Phase 5)** |
| **iOS**: `DeviceActivityReportExtension` | Display-only (opaque tokens) | `family-controls` approval | Yes | Medium | Optional read-only companion tab |
| **iOS**: `FamilyActivityData` (26.4+) | Yes | EU DMA entitlement, 1 app max | EU only | High | **No-Go globally** |
| **iOS**: Shortcuts JSON / Vision OCR | Yes (daily summaries) | User folder/image pick | Yes | Low–Medium | **Recommended Bridge (Phase 3)** |
| **HarmonyOS**: `usageStatistics` (`BUNDLE_ACTIVE_INFO`) | Yes (if granted) | `system_basic` privileged | **Restricted / No for standard apps** | Medium | Use only if eligible; degrade gracefully |
| **HarmonyOS**: Manual timers / Screenshot OCR | Yes (daily summaries) | User image pick | Yes | Low–Medium | **Guaranteed Baseline (Phase 4)** |
