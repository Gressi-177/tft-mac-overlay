# TFTOverlay — Unified Windows & macOS Companion + Web Portal (TFT Set 19)

Vanguard-safe in-game tactical companion for Teamfight Tactics (Set 19), combining a zero-dependency Node.js web portal (`web/`), a shared zero-dependency ESM tactical engine (`shared/tft-domain/`), and a unified Tauri v2 desktop overlay (`desktop/`) supporting Windows 10/11 (WGC + ONNX RapidOCR + LCU) and macOS 14+ (`NSWindow` overlay + `screencapture` + ONNX RapidOCR).

## Architecture Overview

| Module | Stack | Purpose |
|---|---|---|
| `web/` | Node 24 ESM + `node:sqlite` WAL | Meta portal, Team Builder (`02...TFTSet19`), VietQR checkout, multi-OS licensing (`TFTP-...`), & Windows/macOS downloads |
| `shared/tft-domain/` | Zero-dep ESM (`node:test`) | Single source of truth for Vietnamese/EN trigram OCR matching, Team Code & `tftoverlay://` codecs, Coach Engine, Flex DFS, Hypergeometric Pool Math, Economy Projection, HUD Geometry, and Post-Game GPI |
| `desktop/` | Tauri v2 (Rust + WebView2 / WKWebView) | Vanguard-safe external overlay (`WS_EX_NOACTIVATE`, `WDA_EXCLUDEFROMCAPTURE`, Ghost Mode `Alt+G`, `Alt+K` Spotlight, `Alt+M` lazy Meta Hub, `SW_HIDE` Spatial AR, LCU `127.0.0.1` + `TFT.log`, 1 FPS WGC + `ort` RapidOCR ONNX, local 11-table SQLite WAL) |
| `Sources/` | SwiftPM (macOS 14+ legacy) | Preserved intact during Strangler-Fig cutover |

## Quick Start (Windows PowerShell 5.1+ & macOS)

### Prerequisites
- **Node.js `22.5+` / `24.x`** (built-in `node:sqlite`, `node:test`)
- **Rust (`rustup`, MSVC Build Tools + Windows 10/11 SDK on Windows; Xcode CLT on macOS)**
- **TFT Display Mode:** Set League of Legends / TFT to **Borderless (Không Viền)** so the external overlay renders smoothly with zero DLL/DirectX hooks.

### 1. Validate Playbooks, Domain Engine & Web Portal
```powershell
node Scripts/validate_playbooks.mjs
npm --prefix shared/tft-domain test
npm --prefix web test
npm --prefix web start
```
Web portal runs at `http://localhost:8787` (supports Windows & macOS downloads via `RELEASE_WIN_PATH` / `RELEASE_ZIP_PATH`).

### 2. Prepare Desktop Assets, ONNX OCR Models & Verify (`--verify-demo`)
```powershell
powershell -ExecutionPolicy Bypass -File Scripts/build_desktop_win.ps1 -CheckOnly
```
This automatically:
1. Copies `shared/tft-domain/*.mjs` and seed JSON resources (`desktop/scripts/prepare-assets.mjs`).
2. Downloads & SHA-256 verifies `ch_PP-OCRv4_det_infer.onnx`, `latin_PP-OCRv3_rec_infer.onnx`, and `latin_dict.txt` (`Scripts/fetch_ocr_models.mjs`).
3. Runs `cargo test --manifest-path desktop/src-tauri/Cargo.toml` (14 Rust tests).
4. Runs `tft-overlay-desktop.exe --verify-demo` verifying real ONNX RapidOCR, `Path A` (`0ms` skip), `Path B` (`~62ms` shop ROI), and 5-slot shop grid detection across all 4 1080p UMG scenarios.

### 3. Build Release Packages
- **Windows:** `powershell -ExecutionPolicy Bypass -File Scripts/build_desktop_win.ps1 -BundleInstaller`
- **macOS (unified Tauri v2):** `bash Scripts/build_desktop_mac.sh`
- **macOS (legacy Swift app):** `./build_app.sh`

## In-Game Shortcuts (`desktop/`)
- `Alt+T`: Show / Hide Top Dock (`WS_EX_NOACTIVATE` — clicking never steals focus from TFT)
- `Alt+K`: Open Spotlight Quick Palette (`< 5ms` search; restores foreground window on `Enter`/`Esc`)
- `Alt+G`: Toggle Ghost Mode (`WS_EX_TRANSPARENT` click-through)
- `Alt+M`: Lazy-open / toggle Meta Hub (`1180×760`)
- `Alt+C`: Toggle DPI-aware HUD Calibration Mode (persisted per `{winW}x{winH}_ui{scale}`)
- `Alt+S`: Force immediate ONNX HUD scan

## Security & Riot Vanguard Compliance
- Zero DLL injection, zero DirectX hooks, zero `OpenProcess` on `League of Legends.exe`, zero synthetic inputs.
- LCU self-signed TLS is strictly pinned to `127.0.0.1` with redirects/proxies disabled; all cloud requests enforce strict TLS.
- `WDA_EXCLUDEFROMCAPTURE` prevents OBS/stream leakage and capture self-feedback; `spatial-ar` remains hidden (`SW_HIDE`) whenever no Augment cards or calibration mode are active.
