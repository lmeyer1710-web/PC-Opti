//! The "Who woke my PC" command.

/// Who woke the PC last, from `powercfg /lastwake` and `/waketimers`. Read-only. Windows may need an administrator for this; Lathe says so and does not ask for more rights.
#[tauri::command]
pub async fn get_wake_report() -> Result<pcopti_core::wake::WakeView, String> {
    let private: Vec<String> = ["USERNAME", "COMPUTERNAME", "USERDOMAIN"].iter().filter_map(|k| std::env::var(k).ok()).collect();
    crate::blocking(move || Ok(pcopti_win::wake::read(&|t| pcopti_core::scan::redact_text(t, &private)))).await
}
