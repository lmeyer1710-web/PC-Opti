//! The Monitor screen's command. Read-only; names and makers stay on this PC and never go into a scan fact.

use pcopti_win::monitors::{self, MonitorEntry};

#[tauri::command]
pub async fn get_monitors() -> Result<Vec<MonitorEntry>, String> {
    crate::blocking(|| Ok(monitors::entries(monitors::read()?, monitors::edid_bytes))).await
}
