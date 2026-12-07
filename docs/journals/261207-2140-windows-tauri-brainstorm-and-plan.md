---
title: "Windows Native Support & Unified Tauri v2 Architecture Brainstorm"
date: 2026-12-07
status: decided
plan: ../../plans/261207-2140-windows-unified-tauri-overlay/plan.md
---

# Journal: Windows Native Support & Unified Tauri v2 Architecture

## Context
Evaluated how to make the entire `tft-mac-overlay` ecosystem (`web/`, `Scripts/`, and in-game overlay) run smoothly on Windows after observing that `web/` is built on zero-dep Node 24 while `Sources/` is 100% macOS-native (`AppKit`, `ScreenCaptureKit`, `Apple Vision`, `Carbon`).

## What Happened
- Ran `node Scripts/validate_playbooks.mjs` (`7/7` pass, `100/100`) and `npm --prefix web test` directly on Windows (`Node v24.22.3`).
- Discovered that all 3 web test suites fail during `t.after` temp directory cleanup with `EPERM` because `server.close()` in `web/server/index.mjs` does not call `db.close()` on `node:sqlite` `DatabaseSync` or stop `liveMetaWorker` timers.
- Audited platform gaps in `web/server/releaseService.mjs` (`/usr/bin/ditto` and `macos-arm64` assumptions), `web/server/db.mjs` (`device_activations` lacking OS metadata), and `web/public/app.js` (missing VietQR polling + Mac-only copy).
- Evaluated Windows anti-cheat (`Riot Vanguard`), `DirectFlip`/G-Sync compositing, DPI scaling, LCU API access, and OCR options (`Windows.Media.Ocr` vs embedded ONNX `RapidOCR`).

## Decisions
1. **Desktop Stack:** Choose **Tauri v2 (Rust + WebView2)** over C#/WPF and Electron.
2. **Domain Strategy:** Extract tactical engines into a zero-dependency ESM package (`shared/tft-domain/`) reused by both `web/` and `desktop/`, avoiding 3-language duplication.
3. **Migration Strategy:** Use **Strangler-Fig** (`desktop/` ships Windows first in Phases 1–4, keeping `Sources/` intact until macOS parity in Phase 5).
4. **Windows OCR & Sensor:** Use embedded **RapidOCR via `ort` (ONNX Runtime)** (`PP-OCRv4_det` + `latin_PP-OCRv3_rec`) + `Windows.Graphics.Capture` 1 FPS + `<0.05ms` `64×32` luma skip, paired with **LCU `lockfile` API** + `TFT.log` fallback.
5. **Vanguard & FPS Safety:** Zero DLL/DirectX hooks, zero memory reads, `WS_EX_NOACTIVATE | WDA_EXCLUDEFROMCAPTURE`, and `SW_HIDE` on `spatial-ar` whenever augments/calibration are inactive.

## Next
- Execute Phase 1 (`web/` NTFS SQLite close fix + multi-OS licensing/releases + VietQR polling) via `/ck:cook`.
