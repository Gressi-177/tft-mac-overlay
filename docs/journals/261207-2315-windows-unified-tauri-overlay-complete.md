# Technical Journal: Unified Windows & macOS Tauri v2 Overlay Implementation

- **Date:** 2026-12-07
- **Branch:** `main`
- **Plan:** `plans/261207-2140-windows-unified-tauri-overlay/plan.md`

## Architectural Decisions & Outcomes
1. **Windows Web Runtime & Multi-OS Licensing (`697200f`):**
   - Fixed Windows `fileURLToPath` direct-run detection in `web/server/index.mjs`, added `db.close()` + worker cleanup on `server.close()` (eliminating NTFS `EPERM` lock failures), added multi-OS device tracking (`windows`/`macos`), dual-OS release serving, and VietQR order polling.
2. **Zero-Dep Shared ESM Domain (`b09d381`):**
   - Extracted 14 pure-ESM tactical modules (`shared/tft-domain/`, every file `< 200` lines, zero external packages) matching all Swift `TFTDomain` algorithms 1:1 (`10/10` parity tests).
3. **Vanguard-Safe Tauri v2 Windows Companion (`715893a`):**
   - Built `desktop/` with zero npm bundler dependencies (`prepare-assets.mjs` + `withGlobalTauri: true`), Win32 `WS_EX_NOACTIVATE` + `WDA_EXCLUDEFROMCAPTURE` + `0ms` DWM blur + `Alt+G` Ghost Mode + `MachineGuid` SHA-256 hardware ID + native UTF-16 clipboard, 11-table SQLite WAL (`rusqlite` bundled), `3×40m` transactional daily trial + 7-day offline grace, and dual Riot sensor (`127.0.0.1` loopback LCU + `TFT.log` + `PersistedSettings.json`).
   - Replaced `rustls`/`aws-lc-rs` with `reqwest` `native-tls` (Windows SChannel) so Rust builds cleanly on MSVC without CMake/NASM.
4. **Windows Graphics Capture + ONNX RapidOCR + Spatial AR (`0bda80a`):**
   - Pinned SHA-256 checksums for `ch_PP-OCRv4_det_infer.onnx` (`4.7MB`), `latin_PP-OCRv5_mobile_rec` (`7.8MB`), and `latin_dict.txt` via `Scripts/fetch_ocr_models.mjs`.
   - Integrated `ort = "=2.0.0-rc.15"` (`intra_threads = 2`, `inter_threads = 1`, running off Tokio worker threads via `spawn_blocking`), RAII-guarded WinRT WGC + `PrintWindow(PW_RENDERFULLCONTENT)` fallback, `<0.05ms` `64×32` luma skip (`Path A: 0ms`), shop-only ROI (`Path B: 62ms`), `360×48` 5-slot shop gutter detector, and `SW_HIDE` Spatial AR.
   - Code review caught critical JS contract mismatches (`createMetaIndex` object argument, `hud-geometry-resolver` box fields) and D3D11/WGC handle guard hardening — all fixed and verified end-to-end (`--verify-demo` -> `shared/tft-domain` `parseObservations` extracting Stage/Lv/Gold/HP/Shop across all 4 1080p UMG scenarios).
5. **macOS Unification & Dual-OS Packaging (Phase 5):**
   - Added `#[cfg(target_os = "macos")]` adapters (`platform/macos.rs` via raw `libobjc`, `vision/sck_stream.rs`, `vision/apple_vision_ocr.rs`, `GameUserSettings.ini` `UIScale` parser) plus `Scripts/build_desktop_win.ps1` and `Scripts/build_desktop_mac.sh`.
