---
name: tft-playbook-research
description: >-
  Synthesize high-value Teamfight Tactics (TFT / ĐTCL) Challenger playbooks from
  multi-source guides into curated_playbooks.json and local SQLite. Activate when
  researching new TFT comps, updating playbooks for a new patch or set, or
  filtering MetaTFT stat traps before publishing into the macOS app and Web portal.
---

# TFT Playbook Research & Synthesis

Turn raw TFT meta clusters into verified, Challenger-grade step-by-step playbooks stored in [curated_playbooks.json](file:///Users/doantran/dev/personal/tft-mac-overlay/Sources/TFTDomain/Resources/curated_playbooks.json) and synced automatically into both macOS (`tft_local.sqlite`) and Web (`tft_cloud.sqlite`).

Load [playbook-schema.md](references/playbook-schema.md) when authoring entries or checking anti-bias rules and Set-specific mechanics.

## Procedure

### 1. Ground-Truth Lookup Query
Inspect exact `apiName`, `cost`, `role`, `traitsVI`, `unlockVI`, and craftable Vietnamese item names (`nameVI`) in [seed_snapshot.json](file:///Users/doantran/dev/personal/tft-mac-overlay/Sources/TFTDomain/Resources/seed_snapshot.json) before drafting any comp or unit list.
- Exit criterion: every planned champion `apiName` and craftable item `nameVI` is confirmed present in `seed_snapshot.json`.

### 2. Multi-Source Challenger Triangulation
Query at least 3 independent sources via web search or public stats for each archetype (`TFTAcademy` / Dishsoap & Frodan, `Mobalytics`, `TFTFlow`, top Challenger VODs, plus MetaTFT cluster data). Reconcile raw statistics against actual Challenger gameplay to catch known stat biases documented in [playbook-schema.md](references/playbook-schema.md) (Emblem bias, duplicate-item bias, reroll level mislabeling, mechanics-specific item traps, and hidden unlock shortcuts).
- Exit criterion: every selected playbook has >= 3 cited sources and explicit `commitWhen`, `avoidWhen`, `unlockSecrets`, `positioningTips`, and `pivotRoutes`.

### 3. Playbook Synthesis
Add or update curated entries in [curated_playbooks.json](file:///Users/doantran/dev/personal/tft-mac-overlay/Sources/TFTDomain/Resources/curated_playbooks.json) matching a real `PlaystyleKind` (`Fast 9 / 10`, `Fast 8 Chuẩn`, `Reroll Cấp 6`, `Reroll Cấp 7`, or `Linh Hoạt (Flex)`):
- Populate >= 4 chronological `stages` from Stage 2 opener through final cap with collision-free 4x7 hex coordinates (`row` 0..3, `col` 0..6), `itemHolders`, `benchHoldApis`, `transitionInApis`/`transitionOutApis`, and actionable Vietnamese `checklist` tips free of `[F]`/`[D]` hotkey labels.
- Keep index `0` (`lilbear-jazz-set19`, `.fast9` with 6 exact-level stages) and index `1` (`kda-ahri-alune-set19`, `.fast8` `.easy` difficulty) in order so domain regression tests stay green.
- Exit criterion: JSON parses cleanly and all planned comp steps are authored.

### 4. Deterministic Validation & 90+ Rubric Gate
Run the automated validator from the repo root:

```bash
node Scripts/validate_playbooks.mjs
```

Confirm zero referential, hex-bound, Emblem-bias, or hotkey-clutter errors and a quality score >= 90/100 for every playbook. Resolve any reported warning or failing score before proceeding.
- Exit criterion: `validate_playbooks.mjs` exits `0` with `minScore >= 90/100`.

### 5. SQLite Reseed & Suite Verification
Run the full domain and web test suites to verify automatic SQLite ingestion on both Swift (`TFTLocalDatabase`) and Node (`node:sqlite`):

```bash
swift test
cd web && npm test
```

Restart any running local Web server daemon only after both suites pass so `meta_seed_state` hashes and SQLite caches refresh cleanly.
- Exit criterion: `swift test` and `cd web && npm test` both pass with 0 failures and 0 warnings.
