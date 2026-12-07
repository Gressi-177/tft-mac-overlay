use crate::platform::current_platform;
use crate::storage::sqlite_db::now_epoch_secs;
use std::fs::OpenOptions;
use std::io::Write;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::Duration;
use tauri::AppHandle;

static REPORTED: AtomicBool = AtomicBool::new(false);

pub fn is_verify_ui_mode() -> bool {
    std::env::args().any(|a| a == "--verify-ui")
}

fn verify_out_path() -> Option<PathBuf> {
    let args: Vec<String> = std::env::args().collect();
    args.iter()
        .position(|a| a == "--verify-ui-out")
        .and_then(|idx| args.get(idx + 1))
        .map(PathBuf::from)
}

fn emit_verify_report(ok: bool, detail: &str) {
    let payload = serde_json::json!({ "ok": ok, "detail": detail }).to_string();
    if let Some(path) = verify_out_path() {
        if let Some(parent) = path.parent() {
            let _ = std::fs::create_dir_all(parent);
        }
        let _ = std::fs::write(&path, &payload);
    }
    println!("{payload}");
}

fn append_error_log(detail: &str) {
    let dir = current_platform().app_data_dir();
    let _ = std::fs::create_dir_all(&dir);
    let log_path = dir.join("ui-boot.log");
    if let Ok(mut file) = OpenOptions::new().create(true).append(true).open(log_path) {
        let _ = writeln!(file, "[{}] UI boot error: {}", now_epoch_secs(), detail);
    }
}

pub fn maybe_arm_timeout(app: &AppHandle) {
    if !is_verify_ui_mode() {
        return;
    }
    let handle = app.clone();
    std::thread::spawn(move || {
        std::thread::sleep(Duration::from_secs(15));
        if !REPORTED.swap(true, Ordering::SeqCst) {
            emit_verify_report(false, "timeout waiting for WebView2 report_ui_boot");
            handle.exit(1);
        }
    });
}

#[tauri::command]
pub fn report_ui_boot(app: AppHandle, ok: bool, detail: String) -> Result<(), String> {
    if !ok {
        append_error_log(&detail);
    }
    if is_verify_ui_mode() && !REPORTED.swap(true, Ordering::SeqCst) {
        emit_verify_report(ok, &detail);
        app.exit(if ok { 0 } else { 1 });
    }
    Ok(())
}
