pub mod app_state;
pub mod commands;
pub mod commands_vision;
pub mod deep_link;
pub mod hotkey_manager;
pub mod platform;
pub mod riot_sensor;
pub mod storage;
pub mod ui_verifier;
pub mod vision;

use app_state::{ensure_demo_simulator_window, ensure_meta_hub_window, AppState};
use platform::current_platform;
use riot_sensor::collect_sensor_snapshot;
use storage::meta_sync;
use storage::playbook_repo::{hydrate_from_seed_dir, resolve_seeds_dir};
use storage::sqlite_db::SqliteDb;
use std::sync::Arc;
use std::time::Duration;
use tauri::menu::{Menu, MenuItem};
use tauri::tray::TrayIconBuilder;
use tauri::{Emitter, Manager};
use vision::resolve_models_dir;

pub fn run() {
    if std::env::args().any(|a| a == "--verify-demo") {
        run_cli_verify_demo();
        return;
    }

    let platform = current_platform();
    let db_path = platform.app_data_dir().join("tft_local.sqlite");
    let db = Arc::new(SqliteDb::open(db_path).expect("open sqlite db"));
    let default_server = std::env::var("TFT_SERVER_URL").unwrap_or_else(|_| "http://127.0.0.1:4310".into());
    let seeds_dir = resolve_seeds_dir(None);
    let models_dir = resolve_models_dir(None);
    let _ = hydrate_from_seed_dir(&db, &seeds_dir);
    let state = AppState::new(Arc::clone(&db), seeds_dir, models_dir, default_server.clone())
        .expect("initialize TFTOverlay AppState");

    tauri::Builder::default()
        .manage(state)
        .plugin(tauri_plugin_single_instance::init(|app, args, _cwd| {
            let mut handled_link = false;
            for arg in args {
                if arg.starts_with("tftoverlay://") || arg.starts_with("TFTOVERLAY://") {
                    let _ = deep_link::handle_deep_link_url(app, &arg);
                    handled_link = true;
                }
            }
            if !handled_link {
                if let Some(dock) = app.get_webview_window("top-dock") {
                    let _ = dock.unminimize();
                    let _ = dock.show();
                }
            }
        }))
        .on_window_event(|win, event| match event {
            tauri::WindowEvent::CloseRequested { api, .. } if matches!(win.label(), "top-dock" | "quick-palette" | "spatial-ar") => {
                api.prevent_close();
                let _ = win.hide();
            }
            tauri::WindowEvent::Moved(pos) if win.label() == "top-dock" && pos.x > -16000 && pos.y > -16000 => {
                if let Ok(mut guard) = win.app_handle().state::<AppState>().pending_dock_pos.lock() {
                    *guard = Some((pos.x, pos.y));
                }
            }
            _ => {}
        })
        .plugin(tauri_plugin_deep_link::init())
        .plugin(tauri_plugin_global_shortcut::Builder::new().build())
        .setup(move |app| {
            platform::window_bridge::apply_native_window_styles(&app.handle());
            platform::window_bridge::restore_top_dock_pos(&app.handle(), &db);
            ui_verifier::maybe_arm_timeout(&app.handle());
            setup_tray(&app.handle());
            hotkey_manager::register_hotkeys(&app.handle());
            spawn_riot_sensor_loop(app.handle().clone());
            vision::scan_coordinator::spawn_vision_loop(app.handle().clone());
            let verify_db = Arc::clone(&db);
            tauri::async_runtime::spawn(async move {
                let _ = storage::license_repo::verify_saved_license(&verify_db, current_platform()).await;
            });
            meta_sync::spawn_background_sync(Arc::clone(&db), default_server);

            for arg in std::env::args() {
                if arg.starts_with("tftoverlay://") || arg.starts_with("TFTOVERLAY://") {
                    let _ = deep_link::handle_deep_link_url(&app.handle(), &arg);
                }
            }
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            commands::get_bootstrap_bundle,
            commands::get_sensor_snapshot,
            commands::get_overlay_flags,
            commands::set_pinned_comp,
            commands::copy_to_clipboard,
            commands::set_top_dock_expanded,
            commands::set_top_dock_bounds,
            commands::start_top_dock_drag,
            commands::set_ghost_mode_cmd,
            commands::open_meta_hub,
            commands::open_quick_palette,
            commands::dismiss_quick_palette,
            commands::get_entitlement,
            commands::activate_pro_license,
            commands::verify_pro_license,
            commands::start_pro_trial,
            commands::save_user_playbook,
            commands::remove_user_playbook,
            commands::save_hud_calibration,
            commands::get_cloud_player_stats_url,
            commands_vision::set_augment_ar_active,
            commands_vision::trigger_manual_scan,
            commands_vision::open_demo_simulator,
            commands_vision::run_demo_scenario_ocr,
            ui_verifier::report_ui_boot
        ])
        .run(tauri::generate_context!())
        .expect("error running TFTOverlay Tauri app");
}

fn run_cli_verify_demo() {
    #[cfg(windows)]
    {
        let models_dir = resolve_models_dir(None);
        match vision::umg_simulator::run_headless_demo_verification(&models_dir) {
            Ok(report) => {
                println!("{}", serde_json::to_string_pretty(&report).unwrap_or_default());
                let ok = report.get("ok").and_then(|v| v.as_bool()).unwrap_or(false);
                std::process::exit(if ok { 0 } else { 1 });
            }
            Err(err) => {
                eprintln!("verify-demo failed: {err}");
                std::process::exit(1);
            }
        }
    }
    #[cfg(not(windows))]
    {
        eprintln!("--verify-demo requires Windows GDI renderer");
        std::process::exit(1);
    }
}

pub use platform::window_bridge::apply_win_ghost_mode;

fn setup_tray(app: &tauri::AppHandle) {
    let Ok(show_dock) = MenuItem::with_id(app, "toggle-dock", "Hiện / Ẩn Top Dock (Alt+T)", true, None::<&str>) else { return; };
    let Ok(open_hub) = MenuItem::with_id(app, "open-hub", "Mở Meta Hub (Alt+M)", true, None::<&str>) else { return; };
    let Ok(open_pal) = MenuItem::with_id(app, "open-palette", "Tìm nhanh Spotlight (Alt+K)", true, None::<&str>) else { return; };
    let Ok(open_demo) = MenuItem::with_id(app, "open-demo", "Demo Simulator OCR", true, None::<&str>) else { return; };
    let Ok(quit) = MenuItem::with_id(app, "quit", "Thoát TFTOverlay", true, None::<&str>) else { return; };
    let Ok(menu) = Menu::with_items(app, &[&show_dock, &open_hub, &open_pal, &open_demo, &quit]) else { return; };

    let mut builder = TrayIconBuilder::new().menu(&menu).on_menu_event(|app, ev| match ev.id.as_ref() {
        "toggle-dock" => {
            if let Some(win) = app.get_webview_window("top-dock") {
                if win.is_visible().unwrap_or(true) { let _ = win.hide(); } else { let _ = win.show(); }
            }
        }
        "open-hub" => { let _ = ensure_meta_hub_window(app); }
        "open-demo" => { let _ = ensure_demo_simulator_window(app); }
        "open-palette" => {
            app.state::<AppState>().capture_foreground_before_palette();
            if let Some(win) = app.get_webview_window("quick-palette") {
                let _ = win.show();
                let _ = win.set_focus();
                let _ = app.emit("quick-palette-opened", serde_json::json!({}));
            }
        }
        "quit" => app.exit(0),
        _ => {}
    });
    if let Some(icon) = app.default_window_icon() { builder = builder.icon(icon.clone()); }
    let _ = builder.build(app);
}

fn spawn_riot_sensor_loop(app: tauri::AppHandle) {
    tauri::async_runtime::spawn(async move {
        let mut interval = tokio::time::interval(Duration::from_secs(2));
        loop {
            interval.tick().await;
            let state = app.state::<AppState>();
            platform::window_bridge::flush_pending_dock_pos(&state);
            let candidates = current_platform().riot_paths().lockfile_candidates;
            let lcu_status = state.lcu_client.poll_status(&candidates).await;
            let snap = collect_sensor_snapshot(&state.lcu_client, lcu_status, ());
            if snap.game_window.as_ref().map(|g| g.is_foreground).unwrap_or(false) {
                platform::window_bridge::reassert_overlay_topmost(&app);
            }
            if let Ok(mut guard) = state.latest_sensor.lock() { *guard = snap.clone(); }
            let _ = app.emit("riot-sensor-update", &snap);
        }
    });
}
