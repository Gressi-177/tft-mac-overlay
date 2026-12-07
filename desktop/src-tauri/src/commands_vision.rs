use crate::app_state::{ensure_demo_simulator_window, AppState};
use crate::platform::current_platform;
use serde_json::Value;
use tauri::{AppHandle, Emitter, State};

#[tauri::command]
pub fn set_augment_ar_active(app: AppHandle, state: State<'_, AppState>, active: bool) -> Result<(), String> {
    state.augment_ar_active.store(active, std::sync::atomic::Ordering::SeqCst);
    let game = current_platform().locate_game_window();
    crate::vision::scan_coordinator::sync_spatial_ar_window(&app, game.as_ref());
    Ok(())
}

#[tauri::command]
pub fn trigger_manual_scan(state: State<'_, AppState>) -> Result<(), String> {
    state.request_manual_scan();
    Ok(())
}

#[tauri::command]
pub fn open_demo_simulator(app: AppHandle) -> Result<(), String> {
    ensure_demo_simulator_window(&app).map(|_| ())
}

#[tauri::command]
pub async fn run_demo_scenario_ocr(app: AppHandle, state: State<'_, AppState>, scenario_index: usize) -> Result<Value, String> {
    #[cfg(windows)]
    {
        let scenarios = crate::vision::umg_simulator::default_demo_scenarios();
        let sc = scenarios.get(scenario_index).cloned().ok_or("Invalid scenario index")?;
        let engine = state.ocr_engine.clone().ok_or("ONNX OCR models not loaded")?;
        let payload = tokio::task::spawn_blocking(move || {
            let frame = crate::vision::umg_simulator::render_umg_scenario_frame(&sc)?;
            let mut adaptive = crate::vision::scan_coordinator::AdaptiveVisionState::default();
            adaptive.scan_frame(engine.as_ref(), &frame, &sc.name, true)
        })
        .await
        .map_err(|e| e.to_string())??;
        let _ = app.emit("vision-scan-update", &payload);
        serde_json::to_value(payload).map_err(|e| e.to_string())
    }
    #[cfg(not(windows))]
    {
        let _ = (app, state, scenario_index);
        Err("Demo GDI renderer requires Windows".into())
    }
}
