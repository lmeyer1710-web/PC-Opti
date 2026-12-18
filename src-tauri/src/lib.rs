// Rust side of PC-Opti. System calls (registry, services, power plans, NVAPI, sensors)
// will be exposed here as #[tauri::command]s and called from src/lib/api.ts; until then
// the UI runs on the typed mock API.

#[tauri::command]
fn app_version() -> String {
    env!("CARGO_PKG_VERSION").to_string()
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .invoke_handler(tauri::generate_handler![app_version])
        .run(tauri::generate_context!())
        .expect("error while running PC-Opti");
}
