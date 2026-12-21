// Rust side of PC-Opti. The logic lives in two crates: pcopti-core (tweak definitions, the
// change journal and revert; tested everywhere) and pcopti-win (the real registry, PowerShell
// queries, restore points and health checks). This file only exposes them to the UI.

use pcopti_core::journal::{self, Journal};
use pcopti_core::tweaks::{self, ChangePreview, TweakStatus};
use pcopti_win::health::{self, Finding};
use pcopti_win::restore::{self, RestorePoint};
use pcopti_win::system::{self, SystemInfo};
use pcopti_win::winreg_impl::{self, WinRegistry};
use serde::Serialize;
use std::path::PathBuf;
use std::sync::Mutex;

/// Registry writes and the journal are one unit; only one runs at a time.
static WRITE_LOCK: Mutex<()> = Mutex::new(());

fn journal_path() -> PathBuf {
    let base = std::env::var_os("APPDATA").map(PathBuf::from).unwrap_or_else(std::env::temp_dir);
    base.join("PC-Opti").join("journal.json")
}

/// Runs blocking work (PowerShell, registry) off the UI thread.
async fn blocking<T: Send + 'static>(f: impl FnOnce() -> Result<T, String> + Send + 'static) -> Result<T, String> {
    tauri::async_runtime::spawn_blocking(f).await.map_err(|e| e.to_string())?
}

#[tauri::command]
fn app_version() -> String {
    env!("CARGO_PKG_VERSION").to_string()
}

#[tauri::command]
fn is_elevated() -> bool {
    winreg_impl::is_elevated()
}

#[tauri::command]
async fn get_system_info() -> Result<SystemInfo, String> {
    blocking(|| Ok(system::info(&system::read_raw()?))).await
}

#[tauri::command]
async fn get_health() -> Result<Vec<Finding>, String> {
    blocking(|| {
        let raw = system::read_raw()?;
        Ok(health::findings(&raw, winreg_impl::startup_programs().len(), &pcopti_win::today_local()))
    })
    .await
}

#[derive(Serialize)]
struct TweakState {
    id: &'static str,
    status: TweakStatus,
    changes: Vec<ChangePreview>,
}

/// Current state of every registry tweak, read live from the registry.
#[tauri::command]
async fn get_registry_tweaks() -> Result<Vec<TweakState>, String> {
    blocking(|| {
        let reg = WinRegistry;
        tweaks::tweak_defs()
            .iter()
            .map(|d| Ok(TweakState { id: d.id, status: tweaks::status(&reg, d)?, changes: tweaks::preview(&reg, d)? }))
            .collect()
    })
    .await
}

#[tauri::command]
async fn apply_registry_tweaks(ids: Vec<String>) -> Result<usize, String> {
    blocking(move || {
        let _guard = WRITE_LOCK.lock().map_err(|_| "Another change is running".to_string())?;
        let path = journal_path();
        let mut j = Journal::load(&path);
        let mut reg = WinRegistry;
        let result = journal::apply(&mut reg, &mut j, &ids, &pcopti_win::now_local());
        // Save even when a write failed, so the writes that did happen can be reverted.
        j.save(&path)?;
        result
    })
    .await
}

#[tauri::command]
async fn revert_registry_tweak(id: String) -> Result<usize, String> {
    blocking(move || {
        let _guard = WRITE_LOCK.lock().map_err(|_| "Another change is running".to_string())?;
        let path = journal_path();
        let mut j = Journal::load(&path);
        let mut reg = WinRegistry;
        let result = journal::revert_tweak(&mut reg, &mut j, &id);
        j.save(&path)?;
        result
    })
    .await
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct LogRow {
    id: String,
    time: String,
    area: &'static str,
    target: String,
    from: String,
    to: String,
    reverted: bool,
}

#[tauri::command]
async fn get_log() -> Result<Vec<LogRow>, String> {
    blocking(|| {
        Ok(Journal::load(&journal_path())
            .entries
            .iter()
            .map(|e| LogRow { id: e.id.clone(), time: e.time.clone(), area: "registry", target: e.target(), from: e.before_text(), to: e.after.to_string(), reverted: e.reverted })
            .collect())
    })
    .await
}

#[tauri::command]
async fn revert_log_entry(id: String) -> Result<(), String> {
    blocking(move || {
        let _guard = WRITE_LOCK.lock().map_err(|_| "Another change is running".to_string())?;
        let path = journal_path();
        let mut j = Journal::load(&path);
        let mut reg = WinRegistry;
        let result = journal::revert(&mut reg, &mut j, &id);
        j.save(&path)?;
        result
    })
    .await
}

#[tauri::command]
async fn get_restore_points() -> Result<Vec<RestorePoint>, String> {
    blocking(restore::list).await
}

#[tauri::command]
async fn create_restore_point(description: String) -> Result<(), String> {
    blocking(move || restore::create(&description)).await
}

#[tauri::command]
async fn restore_to_point(id: String) -> Result<(), String> {
    blocking(move || restore::restore(&id)).await
}

#[tauri::command]
async fn fan_status() -> Result<serde_json::Value, String> {
    blocking(pcopti_win::fans::status).await
}

#[tauri::command]
async fn fan_setup() -> Result<String, String> {
    blocking(pcopti_win::fans::setup).await
}

#[tauri::command]
async fn fan_start_test(load: String, cpu_target: u32, gpu_target: u32) -> Result<(), String> {
    blocking(move || pcopti_win::fans::start_test(&load, cpu_target, gpu_target)).await
}

/// Opens the 3D stress window (public/stress.html). Done here so the UI needs no extra window permission.
#[tauri::command]
async fn open_stress_window(app: tauri::AppHandle) -> Result<(), String> {
    use tauri::Manager;
    if let Some(w) = app.get_webview_window("stress") {
        return w.show().map_err(|e| e.to_string());
    }
    tauri::WebviewWindowBuilder::new(&app, "stress", tauri::WebviewUrl::App("stress.html".into()))
        .title("PC-Opti 3D stress test")
        .inner_size(1280.0, 720.0)
        .build()
        .map(|_| ())
        .map_err(|e| e.to_string())
}

#[tauri::command]
async fn close_stress_window(app: tauri::AppHandle) -> Result<(), String> {
    use tauri::Manager;
    match app.get_webview_window("stress") {
        Some(w) => w.close().map_err(|e| e.to_string()),
        None => Ok(()),
    }
}

#[tauri::command]
async fn fan_stop_test() -> Result<(), String> {
    blocking(pcopti_win::fans::stop_test).await
}

#[tauri::command]
async fn fan_apply() -> Result<(), String> {
    blocking(pcopti_win::fans::apply).await
}

#[tauri::command]
async fn fan_remove() -> Result<(), String> {
    blocking(pcopti_win::fans::remove).await
}

/// Newest live sensor sample (null until the first one arrives).
#[tauri::command]
async fn get_telemetry() -> Result<Option<serde_json::Value>, String> {
    blocking(pcopti_win::telemetry::latest).await
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .invoke_handler(tauri::generate_handler![
            app_version,
            is_elevated,
            get_system_info,
            get_health,
            get_registry_tweaks,
            apply_registry_tweaks,
            revert_registry_tweak,
            get_log,
            revert_log_entry,
            get_restore_points,
            create_restore_point,
            restore_to_point,
            fan_status,
            fan_setup,
            fan_start_test,
            open_stress_window,
            close_stress_window,
            fan_stop_test,
            fan_apply,
            fan_remove,
            get_telemetry
        ])
        .run(tauri::generate_context!())
        .expect("error while running PC-Opti");
}
